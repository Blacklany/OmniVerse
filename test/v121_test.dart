import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:omniverse/core/theme/app_themes.dart';
import 'package:omniverse/widgets/shared_widgets.dart';

void main() {
  test('app version is 1.2.2+32', () {
    expect(AppState.appVersion, '1.2.2');
    expect(AppState.appBuildNumber, 32);
  });

  testWidgets('PosterCard: 13pt title / 11pt subtitle below artwork',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 112,
            height: 193,
            child: PosterCard(
              title: '测试影片',
              subtitle: '2026 · ★ 8.5',
              badgeLabel: '电影',
            ),
          ),
        ),
      ),
    );
    final title = tester.widget<Text>(find.text('测试影片'));
    final subtitle = tester.widget<Text>(find.text('2026 · ★ 8.5'));
    expect(title.style?.fontSize, 13);
    expect(subtitle.style?.fontSize, 11);
    expect(find.text('电影'), findsOneWidget);
    // Title sits below the artwork, not baked into it.
    expect(
      tester.getTopLeft(find.text('测试影片')).dy,
      greaterThan(100),
    );
  });

  testWidgets('DetailBackdropHeader title is white on dark gradient',
      (tester) async {
    AppPalette.lightMode = true;
    addTearDown(() => AppPalette.lightMode = false);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DetailBackdropHeader(
            title: '详情标题',
            subtitle: '2026 · 动作',
            badges: [('测试站', AppPalette.netflixRed, true)],
          ),
        ),
      ),
    );
    final title = tester.widget<Text>(find.text('详情标题'));
    expect(title.style?.color, Colors.white);
    expect(find.text('测试站'), findsOneWidget);
  });

  testWidgets('bottom nav is frosted (BackdropFilter) in both themes',
      (tester) async {
    for (final light in [false, true]) {
      AppPalette.lightMode = light;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: OmniBottomNavBar(
              selectedIndex: 0,
              accent: Colors.red,
              onDestinationSelected: (_) {},
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('omni-bottom-nav-bar'))).height,
        64 + 1,
      );
    }
    AppPalette.lightMode = false;
  });
}
// Net-disk guard detection (appended group via separate main is not
// possible; see v121_pan_test.dart).
