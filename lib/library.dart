import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sembast/sembast.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'db_native.dart' if (dart.library.js_interop) 'db_browser.dart';

typedef Doc = Map<String, dynamic>;
String uid() => const Uuid().v4();
String timestamp() => DateTime.now().toUtc().toIso8601String();
Doc create(String kind, Doc fields) => {
  'id': uid(),
  'kind': kind,
  'created': timestamp(),
  ...fields,
};
Doc chapter(String book, String volume, String title, String text) => create(
  'chapter',
  {'book': book, 'volume': volume, 'title': title, 'text': text},
);
Doc feedback(Doc ch, int start, int end, String type, String comment) {
  final String body = ch['text'];
  final before = body.substring(0, start);
  return create('note', {
    'ch': ch['id'],
    'chapter': ch['title'],
    'book': ch['book'],
    'volume': ch['volume'],
    'version': ch['v'],
    'source': ch['head'],
    'start': start,
    'end': end,
    'line': before.split('\n').length,
    'column': start - before.lastIndexOf('\n'),
    'quote': body.substring(start, end),
    'before': before.substring(start > 60 ? start - 60 : 0),
    'after': body.substring(end, (end + 60).clamp(0, body.length)),
    'type': type,
    'comment': comment,
    'status': '待修改',
  });
}

int locate(Doc n, Doc ch) {
  final String body = ch['text'], q = n['quote'];
  if (ch['head'] == n['source'] && body.substring(n['start'], n['end']) == q) {
    return n['start'];
  }
  final String full = n['before'] + q + n['after'];
  if (body.contains(full) && body.indexOf(full) == body.lastIndexOf(full)) {
    return body.indexOf(full) + (n['before'] as String).length;
  }
  return body.indexOf(q) == body.lastIndexOf(q) ? body.indexOf(q) : -1;
}

bool active(Doc n) => ['待修改', '待确认'].contains(n['status']);

// Anchor any wider revision to the user's original selection. Never search
// for a different match if the text around the selected passage changed.
({int start, String original}) proposalRange(Doc note, Doc chapter) {
  final proposal = note['codex'];
  final String prefix = proposal?['prefix'] ?? '';
  final String suffix = proposal?['suffix'] ?? '';
  final original = prefix + (note['quote'] as String) + suffix;
  final start = locate(note, chapter) - prefix.length;
  final valid =
      start >= 0 && (chapter['text'] as String).startsWith(original, start);
  return (start: valid ? start : -1, original: original);
}

Doc reopenNote(Doc note) => {...note, 'status': '待修改'}
  ..remove('codex')
  ..remove('target')
  ..remove('replacement');
List<Doc> docs(dynamic list) => [
  for (final value in list) Map<String, dynamic>.from(value),
];

abstract interface class Remote {
  Future<bool> push(Doc event);
  Future<List<Doc>> since(int cursor);
}

class Cloud implements Remote {
  final SupabaseClient client;
  final String owner;
  Cloud(this.client, this.owner);
  void check() {
    if (client.auth.currentUser?.id != owner) throw StateError('登录已失效');
  }

  @override
  Future<bool> push(Doc event) async {
    check();
    return await client
            .rpc(
              'editor_push',
              params: {'p_id': event['event_id'], 'p_items': event['items']},
            )
            .timeout(const Duration(seconds: 18))
        as bool;
  }

  @override
  Future<List<Doc>> since(int cursor) async {
    check();
    return await client
        .from('editor_events')
        .select('seq,event_id,items')
        .eq('owner_id', owner)
        .gt('seq', cursor)
        .order('seq', ascending: true)
        .limit(20)
        .timeout(const Duration(seconds: 18));
  }
}

class Stale implements Exception {
  @override
  String toString() => '另一端已修改，当前操作未覆盖新版。';
}

class Library extends ChangeNotifier {
  Library(this.db, [this.remote]);
  final Database db;
  final Remote? remote;
  final store = intMapStoreFactory.store('events');
  // Reader preferences belong to this device and library, outside the sync log.
  final _mode = StoreRef<String, String>('preferences').record('readingMode');
  Future<String?> readMode() => _mode.get(db);
  Future<void> saveMode(String value) async {
    await _mode.put(db, value);
  }

  // Positions use character offsets, so screen size and page direction can change.
  final _progress = stringMapStoreFactory.store('reader');
  Future<List<Doc>> readProgress() async => [
    for (final row in await _progress.find(db)) row.value,
  ];

  Future<void> rememberPosition(String book, String chapter, int offset) async {
    await db.transaction((tx) async {
      await _progress.record('offset:$chapter').put(tx, {
        'chapter': chapter,
        'offset': offset,
      });
      await _progress.record('book:$book').put(tx, {
        'book': book,
        'chapter': chapter,
      });
      await _progress.record('last').put(tx, {'last': book});
    });
  }

  // Older builds fetched the newest 20 events first. The largest cached
  // sequence is therefore not proof that we have all earlier pages.
  final _checkpoint = StoreRef<String, int>('sync').record('ascending-feed-v1');
  final Map<String, Doc> heads = {};
  final Map<String, List<Doc>> history = {};
  final Map<String, Doc> conflicts = {};
  final List<Doc> pending = [];
  int cursor = 0;
  bool busy = false, failed = false, closed = false;
  Timer? _timer;
  static Future<Library> open({
    SupabaseClient? client,
    String project = 'demo',
  }) async {
    final user = client?.auth.currentUser?.id;
    final lib = Library(
      await openLibrary('fiction_${project}_${user ?? 'local'}'),
      user == null ? null : Cloud(client!, user),
    );
    await lib.load();
    if (user == null && lib.heads.isEmpty) await lib.seed();
    if (user != null) {
      unawaited(lib.sync());
      lib._timer = Timer.periodic(
        const Duration(seconds: 12),
        (_) => lib.sync(),
      );
    }
    return lib;
  }

  List<Doc> list(String kind, [String? book]) =>
      heads.values
          .where(
            (v) => v['kind'] == kind && (book == null || v['book'] == book),
          )
          .toList()
        ..sort((a, b) => a['created'].compareTo(b['created']));
  Future<void> load() async {
    final rows = await store.find(db);
    final through = remote == null ? 0 : await _checkpoint.get(db) ?? 0;
    heads.clear();
    history.clear();
    pending.clear();
    conflicts.clear();
    cursor = through;
    final received = <String>{};
    for (final row in rows) {
      if (row.value['seq'] != null) {
        received.add(row.value['event_id'] as String);
      }
    }
    // Replay committed server events, then verify every offline parent pointer.
    final committed = rows.where((r) => r.value['seq'] != null).toList()
      ..sort(
        (a, b) => (a.value['seq'] as int).compareTo(b.value['seq'] as int),
      );
    final replayed = <String>{};
    for (final row in [
      ...committed,
      ...rows.where((r) => r.value['seq'] == null),
    ]) {
      final e = Doc.from(row.value)..['key'] = row.key;
      if (e['seq'] == null && received.contains(e['event_id'])) continue;
      if (!replayed.add(e['event_id'] as String)) continue;
      final items = docs(e['items']);
      if (e['rejected'] == true ||
          items.any((d) => heads[d['id']]?['head'] != d['base'])) {
        for (final d in items) {
          conflicts[d['id']] = d;
        }
        continue;
      }
      if (e['seq'] == null && remote != null) pending.add(e);
      _apply(e);
    }
    _refresh();
  }

  void _refresh() {
    if (!closed) notifyListeners();
  }

  void _apply(Doc event) {
    for (final d in docs(event['items'])) {
      d['head'] = event['event_id'];
      heads[d['id']] = d;
      (history[d['id']] ??= []).add(d);
    }
  }

  Future<void> _last = Future.value();
  Future<T> _locked<T>(Future<T> Function() task) {
    final next = _last.then((_) => task());
    _last = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<Doc> save(Doc input, [Doc? related]) => _locked(() async {
    final items = <Doc>[];
    for (final d in [input, ?related]) {
      if (heads[d['id']]?['head'] != d['head']) throw Stale();
      items.add(
        {...d, 'base': d['head'], 'v': (d['v'] ?? 0) + 1, 'time': timestamp()}
          ..remove('head'),
      );
    }
    final event = <String, dynamic>{'event_id': uid(), 'items': items};
    final key = await store.add(db, event);
    _apply(event);
    if (remote != null) pending.add({...event, 'key': key});
    _refresh();
    if (remote != null) unawaited(sync());
    return heads[input['id']]!;
  });
  Future<void> sync() async {
    if (busy || remote == null || closed) return;
    busy = true;
    _refresh();
    try {
      while (!closed) {
        if (pending.isNotEmpty) {
          final e = pending.first;
          final ok = await remote!.push(e);
          await _locked(() async {
            if (!ok) {
              await store.record(e['key']).update(db, {'rejected': true});
              await load();
            } else {
              pending.removeAt(0);
            }
          });
          continue;
        }
        final changes = await remote!.since(cursor);
        if (changes.isEmpty) {
          if (pending.isNotEmpty) continue;
          break;
        }
        var through = cursor;
        for (final row in changes) {
          final seq = row['seq'] as int;
          if (seq <= through) throw StateError('同步记录顺序异常');
          through = seq;
        }
        await _locked(() async {
          await db.transaction((tx) async {
            for (final row in changes) {
              final key = await store.findKey(
                tx,
                finder: Finder(
                  filter: Filter.equals('event_id', row['event_id']),
                ),
              );
              if (key == null) {
                await store.add(tx, row);
              } else {
                await store.record(key).put(tx, row);
              }
            }
            // Advance only together with the fully stored, ordered page.
            final previous = await _checkpoint.get(tx) ?? 0;
            if (through > previous) await _checkpoint.put(tx, through);
          });
          await load();
        });
        if (changes.length < 20 && pending.isEmpty) break;
      }
      failed = false;
    } catch (_) {
      failed = true;
    } finally {
      busy = false;
      _refresh();
    }
  }

  Future<void> seed() async {
    final sample = jsonDecode(
      await rootBundle.loadString('assets/sample.json'),
    );
    final b = await save(create('book', {'name': sample['name']}));
    for (final vol in sample['volumes']) {
      for (final item in vol[1]) {
        final ch = await save(chapter(b['id'], vol[0], item[0], item[1]));
        if (item[0].startsWith('第03')) {
          for (final n in sample['notes']) {
            final int i = item[1].indexOf(n[0]);
            await save(
              feedback(ch, i, i + (n[0] as String).length, n[1], n[2]),
            );
          }
        }
      }
    }
    for (final item in sample['lore']) {
      await save(
        create('lore', {
          'book': b['id'],
          'type': item[0],
          'name': item[1],
          'detail': item[2],
          'tags': '',
        }),
      );
    }
  }

  Doc export() => {
    'format': 'novel-editor-2',
    'books': list('book'),
    'chapters': list('chapter'),
    'notes': list('note'),
    'lore': list('lore'),
    'history': history.values.expand((e) => e).toList(),
    'conflicts': conflicts.values.toList(),
  };
  Doc queue(String book) => {
    'generated': timestamp(),
    'pending': [
      for (final n in list(
        'note',
        book,
      ).where(active).where((n) => n['codex'] == null))
        {
          ...n,
          'currentVersion': heads[n['ch']]?['v'],
          'reply': {'id': n['id'], 'quote': n['quote'], 'replacement': '替换文字'},
        },
    ],
  };
  @override
  void dispose() {
    closed = true;
    _timer?.cancel();
    super.dispose();
  }
}
