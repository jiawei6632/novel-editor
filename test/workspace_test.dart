import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_editor/main.dart';
import 'package:novel_editor/library.dart';
import 'package:sembast/sembast_memory.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
    'page boundaries preserve every grapheme and original line ending',
    (tester) async {
      final sample = '春风。👩‍💻e\u0301\r\n\n第二段 海上的风，雨后的路。' * 40;
      final cuts = pageBreaks(
        sample,
        const Size(192, 130),
        const TextStyle(fontSize: 18, height: 1.8),
        TextScaler.linear(1.2),
      );
      final boundaries = <int>{0};
      int offset = 0;
      for (final ch in sample.characters) {
        offset += ch.length;
        boundaries.add(offset);
      }
      expect(cuts.length, greaterThan(2));
      expect(cuts.every(boundaries.contains), isTrue);
      expect(
        [
          for (int i = 1; i < cuts.length; i++)
            sample.substring(cuts[i - 1], cuts[i]),
        ].join(),
        sample,
      );
    },
  );
  testWidgets(
    'fold the library and chapter menus independently and hide the sidebar',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1135, 820);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        final second = await lib.save(create('book', {'name': '雾港'}));
        await lib.save(chapter(second['id'], '卷二', '潮声', '岸上有风。'));
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Workspace(lib: lib, client: MockClient()),
        ),
      );
      await settle(tester);
      expect(find.text('测试书'), findsOneWidget);
      expect(find.text('雾港'), findsOneWidget);
      await tester.tap(find.byTooltip('收起作品列表'));
      await settle(tester);
      expect(find.text('测试书'), findsNothing);
      expect(find.text('潮声'), findsNWidgets(2));
      await tester.tap(find.byTooltip('收起章节目录'));
      await settle(tester);
      expect(find.text('潮声'), findsOneWidget);
      await tester.tap(find.byTooltip('展开作品列表'));
      await settle(tester);
      await tester.tap(find.text('测试书'));
      await settle(tester);
      expect(find.text('第一章'), findsOneWidget);
      await tester.tap(find.byTooltip('展开章节目录'));
      await settle(tester);
      expect(find.text('第一章'), findsNWidgets(2));
      await tester.tap(find.byTooltip('关闭侧栏'));
      await settle(tester);
      expect(find.text('章节目录'), findsNothing);
      await tester.tap(find.byTooltip('打开侧栏'));
      await settle(tester);
      expect(find.text('章节目录'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'swipe horizontally, turn back, and annotate a repeated phrase on page two',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        c = await lib.save({...c, 'text': '白云白云，海上有风。\n' * 150});
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Workspace(lib: lib, client: MockClient()),
        ),
      );
      await settle(tester);
      final first = tester
          .widget<SelectableText>(find.byType(SelectableText))
          .textSpan!
          .toPlainText();
      await tester.drag(find.byType(PageView), const Offset(-310, 0));
      await settle(tester);
      expect(find.textContaining('2 / '), findsOneWidget);
      await tester.tap(find.text('‹ 上一页'));
      await settle(tester);
      expect(find.textContaining('1 / '), findsOneWidget);
      await tester.tap(find.text('下一页 ›'));
      await settle(tester);
      final second = tester.widget<SelectableText>(find.byType(SelectableText));
      final start = second.textSpan!.toPlainText().indexOf('白云');
      second.onSelectionChanged!(
        TextSelection(baseOffset: start, extentOffset: start + 2),
        SelectionChangedCause.longPress,
      );
      await tester.tap(find.text('标错'));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, '第二页的批注');
      await tester.tap(find.text('保存批注'));
      await settle(tester);
      expect(lib.list('note').single['start'], first.length + start);
      expect(lib.list('note').single['quote'], '白云');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('choose a direction, scroll, retain the passage and reopen', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final story = List.generate(170, (i) => '第$i段，海上有风。').join('\n');
    await tester.runAsync(() async {
      c = await lib.save({...c, 'text': story});
    });
    Future<void> open() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Workspace(lib: lib, client: MockClient()),
        ),
      );
      await settle(tester);
    }

    Future<void> select(String label) async {
      await tester.tap(find.byTooltip('阅读方式'));
      await settle(tester);
      await tester.tap(find.text(label).last);
      await settle(tester);
    }

    String passage() => tester
        .widget<SelectableText>(find.byType(SelectableText))
        .textSpan!
        .toPlainText();
    await open();
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await settle(tester);
    final second = passage();
    await select('上下翻页');
    expect(
      tester.widget<PageView>(find.byType(PageView)).scrollDirection,
      Axis.vertical,
    );
    expect(passage(), second);
    await tester.drag(find.byType(PageView), const Offset(-300, 0));
    await settle(tester);
    expect(passage(), second);
    await tester.drag(find.byType(PageView), const Offset(0, -300));
    await settle(tester);
    expect(find.textContaining('3 / '), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(0, 300));
    await settle(tester);
    expect(passage(), second);
    await select('上下滚动');
    expect(find.byType(PageView), findsNothing);
    expect(passage(), story);
    final scroller = find.ancestor(
      of: find.byType(SelectableText),
      matching: find.byType(SingleChildScrollView),
    );
    final controller = tester
        .widget<SingleChildScrollView>(scroller)
        .controller!;
    expect(controller.offset, greaterThan(100));
    await select('左右翻页');
    expect(passage(), second);
    await select('上下滚动');
    await tester.drag(scroller, const Offset(0, -310));
    await settle(tester);
    await tester.drag(scroller, const Offset(0, -310));
    await settle(tester);
    final previousY = tester
        .widget<SingleChildScrollView>(scroller)
        .controller!
        .offset;
    await tester.pumpWidget(const SizedBox.shrink());
    await open();
    expect(
      tester.widget<SingleChildScrollView>(scroller).controller!.offset,
      closeTo(previousY, 42),
    );
    await select('上下翻页');
    expect(story.indexOf(passage()), greaterThan(story.indexOf(second)));
    final savedPassage = passage();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await lib.save(chapter(c['book'], '卷二', '另一章', '另一章正文'));
      final work = await lib.save(create('book', {'name': '另一部作品'}));
      await lib.save(chapter(work['id'], '卷一', '开篇', '另一部作品正文'));
      lib = Library(lib.db);
      await lib.load();
    });
    await open();
    expect(passage(), savedPassage);
    expect(find.text('测试书'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.physicalSize = const Size(320, 690);
    await open();
    expect(
      tester.widget<PageView>(find.byType(PageView)).scrollDirection,
      Axis.vertical,
    );
    await select('左右翻页');
    expect(
      tester.widget<PageView>(find.byType(PageView)).scrollDirection,
      Axis.horizontal,
    );
    expect(lib.history[c['id']]!.length, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('switch UI language on a narrow phone without changing content', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => english.value = false);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 680);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Workspace(lib: lib, client: MockClient()),
      ),
    );
    await settle(tester);
    await tester.tap(find.byTooltip('作品与章节'));
    await settle(tester);
    await tester.tap(find.text('EN'));
    await settle(tester);
    expect(find.text('Chapters'), findsOneWidget);
    await tester.tap(find.byTooltip('Close sidebar'));
    await settle(tester);
    expect(find.text('Flag'), findsOneWidget);
    expect(find.text('第一章'), findsOneWidget);
    expect(
      tester
          .widget<SelectableText>(find.byType(SelectableText))
          .textSpan!
          .toPlainText(),
      c['text'],
    );
    expect((await SharedPreferences.getInstance()).getBool('englishUI'), true);
    await tester.tap(find.text('Review'));
    await settle(tester);
    expect(find.text('Open'), findsOneWidget);
    await tester.tap(find.text('Lore'));
    await settle(tester);
    expect(find.text('Characters'), findsOneWidget);
    expect(lib.history[c['id']]!.length, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('switch novels on desktop and phone, open installation guide', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final b = await lib.save(create('book', {'name': '第二本书'}));
      await lib.save(chapter(b['id'], '卷一', '海风', '示例'));
      await lib.save(
        create('lore', {
          'book': c['book'],
          'type': '人物卡',
          'name': '小雨',
          'detail': '人物简介',
          'tags': '雨',
        }),
      );
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1135, 760);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Workspace(lib: lib, client: MockClient()),
      ),
    );
    await settle(tester);
    expect(find.text('我的作品 · 2'), findsOneWidget);
    await tester.tap(find.text('设定集'));
    await settle(tester);
    expect(find.textContaining('还没有人物卡'), findsOneWidget);
    await tester.tap(find.text('测试书'));
    await settle(tester);
    expect(find.text('小雨'), findsOneWidget);
    await tester.tap(find.text('手机安装与同步'));
    await settle(tester);
    expect(find.text('iPhone · Safari'), findsOneWidget);
    expect(find.text('Android · Chrome'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await settle(tester);
    tester.view.physicalSize = const Size(375, 812);
    await settle(tester);
    await tester.tap(find.text('测试书'));
    await settle(tester);
    await tester.tap(find.text('第二本书'));
    await settle(tester);
    expect(find.textContaining('还没有人物卡'), findsOneWidget);
    await tester.tap(find.byTooltip('作品与章节'));
    await settle(tester);
    await tester.tap(find.text('手机安装与同步'));
    await settle(tester);
    expect(find.text('Android · Chrome'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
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
      await tester.tap(find.text('待修改').last);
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
  testWidgets(
    'Codex suggestions can be rejected, reopened or approved in the app',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Doc note;
      Future<void> propose() async {
        note = await lib.save({
          ...note,
          'status': '待确认',
          'codex': {
            'target': c['head'],
            'replacement': '一只蓝色的',
            'reason': '颜色用字',
            'prefix': '一只',
            'suffix': '的',
          },
        });
      }

      await tester.runAsync(() async {
        note = await lib.save(feedback(c, 5, 7, '错别字', '颜色'));
        await propose();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Workspace(lib: lib, client: MockClient()),
        ),
      );
      await settle(tester);
      Future<void> tap(String text) async {
        final button = find.text(text).last;
        await tester.ensureVisible(button);
        await tester.tap(button);
        await settle(tester);
      }

      await tap('修订台');
      await tap('Codex 建议 · 查看对照');
      expect(find.text('一只兰色的'), findsOneWidget);
      await tap('拒绝建议');
      expect(lib.heads[note['id']]!['status'], '已拒绝');
      expect(lib.history[c['id']]!.length, 1);
      await tap('已拒绝');
      await tap('颜色');
      await tap('重新提交');
      note = lib.heads[note['id']]!;
      expect(note['codex'], isNull);
      await tester.runAsync(propose);
      await settle(tester);
      await tap('未完成');
      await tap('Codex 建议 · 查看对照');
      await tap('确认替换');
      expect(lib.heads[c['id']]!['text'], '窗外有一只蓝色的小鸟。');
      expect(lib.heads[note['id']]!['status'], '已解决');
      expect(lib.history[c['id']]!.length, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
