import 'package:flutter_test/flutter_test.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:novel_editor/library.dart';

class Server implements Remote {
  final events = <Doc>[];
  final heads = <String, String>{};
  bool online = true;
  @override
  Future<bool> push(Doc event) async {
    if (!online) throw StateError('offline');
    if (events.any((e) => e['event_id'] == event['event_id'])) return true;
    final items = docs(event['items']);
    if (items.any((d) => heads[d['id']] != d['base'])) return false;
    for (final d in items) {
      heads[d['id']] = event['event_id'];
    }
    events.add({
      'seq': events.length + 1,
      'items': items,
      'event_id': event['event_id'],
    });
    return true;
  }

  @override
  Future<List<Doc>> since(int cursor) async {
    if (!online) throw StateError('offline');
    return events.skip(cursor).take(20).toList();
  }
}

Future<void> drain(Library lib) async {
  while (lib.busy) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  await lib.sync();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('wider suggestions fail closed when context changes', () {
    final c = {...chapter('book', 'V', 'C', '春风轻轻吹过。'), 'head': 'a', 'v': 1};
    final n = {
      ...feedback(c, 2, 4, '其他', '改写'),
      'codex': {'prefix': '春风', 'suffix': '吹过'},
    };
    expect(proposalRange(n, c).start, 0);
    expect(
      proposalRange(n, {...c, 'head': 'b', 'text': '前文。春风轻轻吹过。'}).start,
      3,
    );
    expect(proposalRange(n, {...c, 'head': 'c', 'text': '晚风轻轻吹过。'}).start, -1);
  });
  test(
    'repair two descending legacy pages without losing an offline edit',
    () async {
      final server = Server();
      final db = await databaseFactoryMemory.openDatabase(uid());
      final cached = Library(db, server);
      final books = [
        for (final name in ['北城', '南城']) create('book', {'name': name}),
      ];
      Future<void> put(Doc d) async {
        await server.push({
          'event_id': uid(),
          'items': [
            {...d, 'v': 1, 'base': null},
          ],
        });
      }

      for (final b in books) {
        await put(b);
        for (int i = 1; i <= 13; i++) {
          await put(chapter(b['id'], '第一卷', '第$i章', '原文'));
        }
      }
      for (final row in server.events.reversed.take(20)) {
        await cached.store.add(db, row);
      }
      for (final b in books) {
        for (int i = 0; i < (b == books.first ? 26 : 28); i++) {
          await put(create('lore', {'book': b['id'], 'name': '记录$i'}));
        }
      }
      for (final row in server.events.reversed.take(20)) {
        await cached.store.add(db, row);
      }
      await cached.load();
      expect(cached.list('book').length, 1);
      expect(cached.list('lore').length, 20);
      server.online = false;
      final draft = await cached.save({
        ...cached.list('chapter', books.last['id']).last,
        'text': '本机离线修改',
      });
      await drain(cached);
      expect(cached.pending.length, 1);
      server.online = true;
      await drain(cached);
      final reopened = Library(db, server);
      await reopened.load();
      expect(reopened.cursor, 83);
      expect(reopened.list('book').length, 2);
      expect(reopened.list('chapter', books.first['id']).length, 13);
      expect(reopened.list('chapter', books.last['id']).length, 13);
      expect(reopened.list('lore', books.first['id']).length, 26);
      expect(reopened.list('lore', books.last['id']).length, 28);
      expect(reopened.heads[draft['id']]!['text'], '本机离线修改');
      expect(reopened.conflicts, isEmpty);
      expect(reopened.history[draft['id']]!.length, 2);
      expect(await reopened.store.count(db), 83);
    },
  );
  test(
    'phone edit reaches a reopened PC after a multi-page library sync',
    () async {
      final server = Server();
      final pc = Library(
        await databaseFactoryMemory.openDatabase(uid()),
        server,
      );
      final phone = Library(
        await databaseFactoryMemory.openDatabase(uid()),
        server,
      );
      for (final name in ['北城', '南城']) {
        final b = await pc.save(create('book', {'name': name}));
        for (int i = 1; i <= 13; i++) {
          await pc.save(chapter(b['id'], '第一卷', '第$i章', '初稿'));
        }
        await pc.save(
          create('lore', {
            'book': b['id'],
            'type': '人物卡',
            'name': name,
            'detail': '角色',
            'tags': '',
          }),
        );
      }
      await drain(pc);
      await drain(phone);
      expect(phone.list('book').length, 2);
      final first = phone.list('book').first;
      expect(phone.list('chapter', first['id']).length, 13);
      expect(phone.list('lore', first['id']).single['name'], first['name']);
      final selected = phone.list('chapter', first['id']).first;
      await phone.save({...selected, 'text': '手机修订'});
      await drain(phone);
      final reopened = Library(pc.db, server);
      await reopened.load();
      await drain(reopened);
      expect(reopened.heads[selected['id']]!['text'], '手机修订');
      expect(
        reopened.list('chapter').where((c) => c['text'] == '初稿').length,
        25,
      );
    },
  );
  test(
    'feedback preserves exact duplicate, UTF-16 offset and version',
    () async {
      final db = await databaseFactoryMemory.openDatabase(uid());
      final l = Library(db);
      final c = await l.save(chapter('b', 'v', 't', '错字\n😺错字'));
      final n = feedback(c, 5, 7, '错字', '校对');
      expect(n['line'], 2);
      expect(n['column'], 3);
      expect(n['quote'], '错字');
      expect(locate(n, c), 5);
      await l.save(n);
      await l.save({...c, 'text': '新版'});
      expect(l.save(c), throwsA(isA<Stale>()));
      await l.load();
      expect(l.history[c['id']]!.length, 2);
      expect(l.queue('b')['pending'].single['quote'], '错字');
    },
  );
  test(
    'two offline writers, retry, rejected branch and atomic approval',
    () async {
      final s = Server();
      final a = Library(await databaseFactoryMemory.openDatabase(uid()), s);
      final b = Library(await databaseFactoryMemory.openDatabase(uid()), s);
      final c = await a.save(chapter('b', 'v', 't', '原文'));
      await drain(a);
      await drain(b);
      expect(b.heads[c['id']]?['text'], '原文');
      s.online = false;
      await b.save({...c, 'text': '手机'});
      await drain(b);
      expect(b.failed, isTrue);
      final again = Library(b.db, s);
      await again.load();
      expect(again.pending.length, 1);
      s.online = true;
      final pc = await a.save({...c, 'text': '电脑'});
      await drain(a);
      await drain(again);
      expect(again.conflicts[c['id']]?['text'], '手机');
      expect(again.heads[c['id']]?['text'], '电脑');
      final n = await again.save(feedback(pc, 0, 2, '逻辑', '意见'));
      await drain(again);
      await drain(a);
      await a.save({...pc, 'text': '确认结果'}, {...n, 'status': '已解决'});
      await drain(a);
      await drain(again);
      expect(again.heads[c['id']]?['text'], '确认结果');
      expect(again.queue('b')['pending'], isEmpty);
      expect(s.events.length, 4);
    },
  );
}
