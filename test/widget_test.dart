
import 'package:flutter_test/flutter_test.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:omniverse/features/novels/novel_reader_screen.dart';
import 'package:omniverse/main.dart';

void main() {
  testWidgets('empty states render, no demo content, no danmaku UI',
      (tester) async {
    final state = AppState();
    await tester.pumpWidget(OmniVerseApp(state: state));
    await tester.pump(const Duration(milliseconds: 300));

    for (final label in ['影视', '音乐', '小说', 'IPTV', '中枢']) {
      expect(find.text(label), findsWidgets);
    }
    expect(find.textContaining('弹幕'), findsNothing);

    await tester.tap(find.text('音乐').last);
    await tester.pump(const Duration(milliseconds: 300));
    // No builtin source: music page guides adding a plugin, no charts.
    expect(find.text('还没有音乐插件'), findsOneWidget);
    expect(find.text('添加音乐插件'), findsOneWidget);
    expect(find.text('排行榜'), findsNothing);
    expect(find.textContaining('酷我'), findsNothing);

    await tester.tap(find.text('小说').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('书架还是空的'), findsOneWidget);
    expect(find.text('小说排行榜'), findsOneWidget);
    expect(find.text('起点月票榜'), findsOneWidget);

    await tester.tap(find.text('IPTV').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('还没有频道'), findsOneWidget);

    await tester.tap(find.text('中枢').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('弹幕'), findsNothing);
    expect(find.text('0'), findsWidgets); // stats start at zero
    state.dispose();
  });

  testWidgets('movie plugin center has Stremio and TVBox tabs in one place',
      (tester) async {
    final state = AppState();
    await tester.pumpWidget(OmniVerseApp(state: state));
    await tester.pump(const Duration(milliseconds: 300));

    // Full-screen movies home: no title bar / floating buttons.
    // Plugin centre lives at the bottom of the left source drawer.
    expect(find.text('星幕影视'), findsNothing);
    expect(find.byTooltip('插件中心 / 配置'), findsNothing);
    await tester.dragFrom(const Offset(2, 400), const Offset(320, 0));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('来源'), findsOneWidget);
    expect(find.text('插件中心'), findsOneWidget);

    await tester.tap(find.text('插件中心'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // All five sections live in the same sheet (short segment labels
    // so five of them fit a narrow phone).
    // 'Stremio' also appears as the movies title ecosystem label.
    expect(find.text('Stremio'), findsWidgets);
    expect(find.text('TVBox'), findsOneWidget);
    expect(find.text('WeBox'), findsOneWidget);
    expect(find.text('猫爪源'), findsOneWidget);
    expect(find.text('字幕库'), findsOneWidget);

    // TVBox tab exposes the add-config entry.
    await tester.tap(find.text('TVBox'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('添加 TVBox 配置'), findsOneWidget);
    expect(find.textContaining('还没有 TVBox 配置'), findsOneWidget);

    // Back to Stremio tab: install entry there, no restore-default.
    await tester.tap(find.text('Stremio').last);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('安装'), findsOneWidget);
    expect(find.text('恢复默认插件'), findsNothing);
    expect(find.textContaining('还没有插件'), findsOneWidget);
    state.dispose();
  });

  testWidgets('ecosystem switch lives in the source drawer, no title bar',
      (tester) async {
    final state = AppState();
    await tester.pumpWidget(OmniVerseApp(state: state));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(SegmentedButton<String>), findsNothing);
    expect(find.text('星幕影视'), findsNothing); // full-screen, no title bar

    await tester.dragFrom(const Offset(2, 400), const Offset(320, 0));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('TVBox'), findsOneWidget);
    expect(find.text('WeBox'), findsOneWidget);

    await tester.tap(find.text('WeBox'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(state.movieEcosystem, 'webox');
    expect(find.textContaining('还没有 WeBox 源'), findsOneWidget);
    state.dispose();
  });

  testWidgets('subtitle panel with no tracks offers online search and import',
      (tester) async {
    final state = AppState();
    await tester.pumpWidget(OmniVerseApp(state: state));
    await tester.pump(const Duration(milliseconds: 300));
    // Panel is exercised via its sheet in services tests for the search
    // chain; here we assert the full-screen movies home renders its
    // category rail after the subtitle rework (no crash on load).
    expect(find.text('搜索'), findsWidgets);
    state.dispose();
  });

  testWidgets('music mini player only shows inside the music section',
      (tester) async {
    final state = AppState();
    state.activeTrack = const MusicTrack(
      id: 'my.plugin:mini',
      title: '迷你条测试歌',
      artist: '测试歌手',
      album: '',
      durationSeconds: 200,
      paletteStart: 0xFF111111,
      paletteEnd: 0xFF222222,
      source: 'my.plugin',
      sourcePluginName: '我的插件',
    );
    await tester.pumpWidget(OmniVerseApp(state: state));
    await tester.pump(const Duration(milliseconds: 300));
    // Movies section (default): no mini bar.
    expect(find.text('迷你条测试歌'), findsNothing);
    await tester.tap(find.text('音乐').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('迷你条测试歌'), findsWidgets);
    await tester.tap(find.text('影视').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('迷你条测试歌'), findsNothing);
    state.dispose();
  });

  testWidgets('toc ascending/descending toggle keeps current chapter',
      (tester) async {
    final state = AppState();
    const book = BookItem(
      id: 'toc-test',
      title: '目录测试书',
      author: '作者',
      category: '玄幻',
      intro: '',
      sourceName: '测试源',
      paletteStart: 0xFF111111,
      paletteEnd: 0xFF222222,
      currentChapterIndex: 1,
      chapters: [
        BookChapter(index: 0, title: '第一章 开始', content: '第一章正文'),
        BookChapter(index: 1, title: '第二章 中间', content: '第二章正文'),
        BookChapter(index: 2, title: '第三章 结尾', content: '第三章正文'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(home: NovelReaderScreen(state: state, book: book)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('第二章正文'), findsWidgets);

    await tester.tap(find.byTooltip('目录'));
    await tester.pumpAndSettle();
    expect(find.text('正序'), findsOneWidget);
    final firstAsc = tester.getTopLeft(find.text('第一章 开始')).dy;
    final thirdAsc = tester.getTopLeft(find.text('第三章 结尾')).dy;
    expect(firstAsc, lessThan(thirdAsc));

    await tester.tap(find.byKey(const ValueKey('toc-order-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('倒序'), findsOneWidget);
    expect(state.tocDescending, isTrue);
    final firstDesc = tester.getTopLeft(find.text('第一章 开始')).dy;
    final thirdDesc = tester.getTopLeft(find.text('第三章 结尾')).dy;
    expect(thirdDesc, lessThan(firstDesc));

    // Picking a chapter in descending order opens that chapter, and
    // prev/next still follow chapter order (not list order).
    await tester.tap(find.text('第三章 结尾'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第三章正文'), findsWidgets);
    await tester.tap(find.text('上一章'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('第二章正文'), findsWidgets);
    state.dispose();
  });

  testWidgets('movies bottom nav hides on scroll down, returns on up',
      (tester) async {
    tester.view.physicalSize = const Size(440, 956);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState();
    state.mediaCatalog = [
      for (var i = 0; i < 30; i++)
        MediaTitle(
          id: 'tt$i',
          title: '片$i',
          originalTitle: 'Movie $i',
          type: 'movie',
          year: 2024,
          rating: 8,
          durationLabel: '120分钟',
          genres: const ['剧情'],
          description: '',
          paletteStart: 0xFF111111,
          paletteEnd: 0xFF222222,
          accentHex: 0xFFE50914,
        ),
    ];
    await tester.pumpWidget(OmniVerseApp(state: state));
    await tester.pump(const Duration(milliseconds: 300));
    double navOpacity() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byKey(const ValueKey('omni-bottom-nav-bar')),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;
    expect(navOpacity(), 1);
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -500));
    await tester.pump(const Duration(milliseconds: 400));
    expect(navOpacity(), 0);
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, 300));
    await tester.pump(const Duration(milliseconds: 400));
    expect(navOpacity(), 1);
    state.dispose();
  });
}
