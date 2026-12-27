import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:omniverse/core/catalog_organizer.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:omniverse/core/theme/app_themes.dart';
import 'package:omniverse/widgets/shared_widgets.dart';

MediaTitle title(String id, String name) => MediaTitle(
  id: id,
  title: name,
  originalTitle: name,
  type: 'series',
  year: 2024,
  rating: 8,
  durationLabel: '45m',
  genres: const ['Drama'],
  description: '',
  paletteStart: 0,
  paletteEnd: 0,
  accentHex: 0,
);

void main() {
  test('app version is 1.2.2+31', () {
    expect(AppState.appVersion, '1.2.2');
    expect(AppState.appBuildNumber, 31);
  });

  group('continue watching title aggregation', () {
    test('same title from several sources stacks into one group', () {
      final groups = CatalogOrganizer.groupByTitle([
        title('a', '繁花'),
        title('b', '繁花 第1季'),
        title('c', '漫长的季节'),
        title('d', '繁花 S01E05'),
      ]);
      expect(groups.length, 2);
      expect(groups.first.map((m) => m.id), ['a', 'b', 'd']);
      expect(groups.last.map((m) => m.id), ['c']);
    });

    test('title key ignores case, spaces and punctuation', () {
      expect(
        CatalogOrganizer.titleGroupKey('The Last of Us'),
        CatalogOrganizer.titleGroupKey('the-last-of-us'),
      );
      expect(
        CatalogOrganizer.titleGroupKey('庆余年 第二季'),
        CatalogOrganizer.titleGroupKey('庆余年'),
      );
    });

    test('duplicate ids inside a group are kept once', () {
      final groups = CatalogOrganizer.groupByTitle([
        title('a', '繁花'),
        title('a', '繁花'),
      ]);
      expect(groups.single.length, 1);
    });
  });

  test('spring curve settles at 1 with a small overshoot', () {
    const curve = OmniSpringCurve();
    expect(curve.transform(0), 0);
    expect(curve.transform(1), 1);
    expect(curve.transform(0.8), greaterThan(1));
    expect(curve.transform(0.8), lessThan(1.05));
  });

  testWidgets('top capsule nav renders destinations and reports taps', (
    tester,
  ) async {
    var tapped = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: OmniTopCapsuleNav(
              selectedIndex: 0,
              accent: Colors.red,
              onDestinationSelected: (i) => tapped = i,
            ),
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('omni-top-capsule-nav')), findsOneWidget);
    expect(find.text('影视'), findsOneWidget);
    expect(find.text('中枢'), findsOneWidget);
    await tester.tap(find.text('音乐'));
    expect(tapped, 1);
  });

  testWidgets('poster card carries its hero tag', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 112,
            height: 196,
            child: PosterCard(title: '繁花', heroTag: 'grid-a'),
          ),
        ),
      ),
    );
    final hero = tester.widget<Hero>(find.byType(Hero));
    expect(hero.tag, 'grid-a');
  });

  testWidgets('scrub slider previews during drag, seeks once on release', (
    tester,
  ) async {
    final seeks = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: ScrubSlider(value: 10, max: 100, onSeek: seeks.add),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(Slider)),
    );
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    // Still dragging: no seek yet, preview bubble visible.
    expect(seeks, isEmpty);
    await gesture.up();
    await tester.pump();
    expect(seeks.length, 1);
    expect(seeks.single, greaterThan(10));
  });

  testWidgets('frosted card and press scale render child', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PressScale(child: FrostedCard(child: Text('磨砂卡片'))),
        ),
      ),
    );
    expect(find.text('磨砂卡片'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
  });
}
