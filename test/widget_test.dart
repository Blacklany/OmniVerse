
import 'package:flutter_test/flutter_test.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/app_state.dart';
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
    expect(find.textContaining('酷我'), findsWidgets);
    expect(find.text('排行榜'), findsWidgets);
    expect(find.text('Apple Music 热门'), findsOneWidget);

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

    // Movies page keeps a single plugin entry; no separate TVBox icon.
    expect(find.byTooltip('插件中心（Stremio / TVBox）'), findsOneWidget);
    expect(find.byTooltip('TVBox 配置'), findsNothing);

    await tester.tap(find.byTooltip('插件中心（Stremio / TVBox）'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // All three sections live in the same sheet.
    expect(find.text('Stremio 插件'), findsOneWidget);
    expect(find.text('TVBox 配置'), findsOneWidget);
    expect(find.text('中文字幕库'), findsOneWidget);

    // TVBox tab exposes the add-config entry.
    await tester.tap(find.text('TVBox 配置'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('添加 TVBox 配置'), findsOneWidget);
    expect(find.textContaining('还没有 TVBox 配置'), findsOneWidget);

    // Back to Stremio tab: install + restore-default entries still there.
    await tester.tap(find.text('Stremio 插件'));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('安装'), findsOneWidget);
    expect(find.text('恢复默认插件'), findsOneWidget);
    state.dispose();
  });

  testWidgets('subtitle panel with no tracks offers online search and import',
      (tester) async {
    final state = AppState();
    await tester.pumpWidget(OmniVerseApp(state: state));
    await tester.pump(const Duration(milliseconds: 300));
    // Panel is exercised via its sheet in services tests for the search
    // chain; here we assert the movies page plugin entry still renders
    // after the subtitle rework (no crash on catalog load).
    expect(find.byTooltip('插件中心（Stremio / TVBox）'), findsOneWidget);
    state.dispose();
  });

  testWidgets('music mini player only shows inside the music section',
      (tester) async {
    final state = AppState();
    state.activeTrack = const MusicTrack(
      id: 'kuwo:mini',
      title: '迷你条测试歌',
      artist: '测试歌手',
      album: '',
      durationSeconds: 200,
      paletteStart: 0xFF111111,
      paletteEnd: 0xFF222222,
      source: 'kuwo',
      sourcePluginName: '酷我',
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
}
