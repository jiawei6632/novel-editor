import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_editor/main.dart';
import 'package:novel_editor/library.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MockClient extends Fake implements SupabaseClient {}

Future<void> settle(WidgetTester t) async {
  for (int n = 0; n < 10; n++) {
    await t.pump(const Duration(milliseconds: 70));
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4)),
    );
  }
  await t.pumpAndSettle();
}

void main() {
  late Library lib;
  late Doc c;
  setUp(() async {
    lib = Library(await databaseFactoryMemory.openDatabase(uid()));
    final b = await lib.save(create('book', {'name': '测试书'}));
    c = await lib.save(chapter(b['id'], '第一卷', '第一章', '窗外有一只兰色的小鸟。'));
  });
  testWidgets(
    'edit chapter, annotate on phone and confirm replacement',
    (tester) async {
      final client = MockClient();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Workspace(lib: lib, client: client),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('编辑'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, '窗外有一只兰色的小鸟。新增段落。');
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(lib.heads[c['id']]!['v'], 2);
      await tester.tap(find.text('阅读'));
      await settle(tester);
      tester.view.physicalSize = const Size(390, 844);
      await settle(tester);
      await tester.tap(find.text('标错'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, '兰色');
      await tester.enterText(find.byType(TextField).last, '蓝色');
      await tester.tap(find.text('保存批注'));
      await settle(tester);
      expect(lib.list('note').single['start'], 5);
      await tester.tap(find.text('修订台'));
      await settle(tester);
      await tester.tap(find.text('待修改'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, '蓝色');
      await tester.tap(find.text('保存提案并对照差异'));
      await settle(tester);
      expect(lib.heads[c['id']]!['text'], contains('兰色'));
      await tester.tap(find.text('确认替换'));
      await settle(tester);
      expect(lib.heads[c['id']]!['text'], contains('蓝色'));
      expect(lib.list('note').single['status'], '已解决');
      expect(lib.history[c['id']]!.length, 3);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    timeout: const Timeout(Duration(seconds: 25)),
  );
}
