import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:omniverse/widgets/cinema_wall.dart';
import 'package:omniverse/core/services/app_state.dart';

void main() {
  test('picture mode defaults to fill and cycles three modes', () {
    final state = AppState();
    expect(state.videoPictureMode, VideoPictureMode.fill);
    expect(VideoPictureMode.fill.next, VideoPictureMode.stretch);
    expect(VideoPictureMode.stretch.next, VideoPictureMode.contain);
    expect(VideoPictureMode.contain.next, VideoPictureMode.fill);
    expect(VideoPictureMode.fromName('stretch'), VideoPictureMode.stretch);
    expect(VideoPictureMode.fromName(null), VideoPictureMode.fill);
    expect(VideoPictureMode.fromName('bogus'), VideoPictureMode.fill);
  });

  testWidgets('OverlayPosterCard overlays title and rating on artwork',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 180,
            height: 260,
            child: OverlayPosterCard(
              title: '沙丘 3',
              subtitle: '评分： 7.4',
              large: true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('沙丘 3'), findsOneWidget);
    expect(find.text('评分： 7.4'), findsOneWidget);
  });

  testWidgets('OverlayPosterCard hides empty subtitle (no fake rating)',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 120,
            height: 180,
            child: OverlayPosterCard(title: '某部影片'),
          ),
        ),
      ),
    );
    expect(find.text('某部影片'), findsOneWidget);
    expect(find.textContaining('评分：'), findsNothing);
  });

  testWidgets('CinemaCategoryRail shows labels and taps through',
      (tester) async {
    var tapped = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CinemaCategoryRail(
            items: [
              CinemaCategory(
                label: '搜索',
                selected: false,
                onTap: () => tapped = '搜索',
              ),
              CinemaCategory(
                label: '推荐',
                selected: true,
                onTap: () => tapped = '推荐',
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('搜索'), findsOneWidget);
    expect(find.text('推荐'), findsOneWidget);
    await tester.tap(find.text('搜索'));
    expect(tapped, '搜索');
  });

  testWidgets('CinemaSourceDrawer highlights current source with check',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          drawer: CinemaSourceDrawer(
            sections: [
              (
                '生态',
                [
                  CinemaDrawerEntry(
                    label: '豆瓣|首页',
                    selected: true,
                    onTap: () {},
                  ),
                  CinemaDrawerEntry(
                    label: '玩偶|4K',
                    selected: false,
                    onTap: () {},
                  ),
                ],
              ),
            ],
          ),
          body: const SizedBox.shrink(),
        ),
      ),
    );
    final state = tester.state<ScaffoldState>(find.byType(Scaffold));
    state.openDrawer();
    await tester.pumpAndSettle();
    expect(find.text('来源'), findsOneWidget);
    expect(find.text('豆瓣|首页'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byIcon(Icons.folder_outlined), findsOneWidget);
  });

  testWidgets('drawer footer stays visible above bottom nav with long list',
      (tester) async {
    tester.view.physicalSize = const Size(440, 956);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var footerTaps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          drawer: CinemaSourceDrawer(
            sections: [
              (
                'Stremio 插件',
                [
                  for (var i = 0; i < 30; i++)
                    CinemaDrawerEntry(
                      label: '插件$i',
                      selected: i == 0,
                      onTap: () {},
                    ),
                ],
              ),
            ],
            footer: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
              child: InkWell(
                onTap: () => footerTaps++,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                  child: Text('插件中心'),
                ),
              ),
            ),
          ),
          body: const SizedBox.shrink(),
        ),
      ),
    );
    final state = tester.state<ScaffoldState>(find.byType(Scaffold));
    state.openDrawer();
    await tester.pumpAndSettle();
    // Footer is fixed (not at the end of the scroll list) and ends
    // above the 64-high shell bottom-nav overlay.
    final footer = find.text('插件中心');
    expect(footer, findsOneWidget);
    expect(tester.getRect(footer).bottom, lessThanOrEqualTo(956 - 64));
    await tester.tap(footer);
    expect(footerTaps, 1);
  });

  test('cinemaRailPic rotates real posters, null when none', () {
    final pics = ['https://a/1.jpg', null, 'https://a/2.jpg', 'https://a/1.jpg'];
    expect(cinemaRailPic(pics, 0), 'https://a/1.jpg');
    expect(cinemaRailPic(pics, 1), 'https://a/2.jpg');
    expect(cinemaRailPic(pics, 2), 'https://a/1.jpg');
    expect(cinemaRailPic([null, ''], 0), isNull);
  });

  test('cinemaCleanLabel maps unknown to 未知', () {
    expect(cinemaCleanLabel('unknown'), '未知');
    expect(cinemaCleanLabel(' Unknown '), '未知');
    expect(cinemaCleanLabel('大陆'), '大陆');
  });

  testWidgets('wall first row is 2 large cards on phone width',
      (tester) async {
    tester.view.physicalSize = const Size(440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => CustomScrollView(
              slivers: cinemaWallSlivers(
                context: context,
                itemCount: 8,
                builder: (i, large) => OverlayPosterCard(
                  title: '片$i',
                  large: large,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final first = tester.getRect(find.text('片0'));
    final second = tester.getRect(find.text('片1'));
    final third = tester.getRect(find.text('片2'));
    // First two share the large row; third starts the denser grid
    // below, narrower than a large card.
    expect(second.top, closeTo(first.top, 1));
    expect(third.top, greaterThan(first.top + 100));
    expect(third.width, lessThan(first.width));
  });
}
