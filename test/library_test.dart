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
