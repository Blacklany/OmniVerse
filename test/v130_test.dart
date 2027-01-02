import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:omniverse/widgets/cinema_wall.dart';

void main() {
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
}
