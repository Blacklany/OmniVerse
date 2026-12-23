import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:omniverse/core/theme/app_themes.dart';
import 'package:omniverse/widgets/shared_widgets.dart';

void main() {
  testWidgets('bottom nav bar height is 64 + bottom safe area',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: 34),
          ),
          child: Scaffold(
            bottomNavigationBar: OmniBottomNavBar(
              selectedIndex: 0,
              accent: Colors.red,
              onDestinationSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    final size = tester.getSize(
      find.byKey(const ValueKey('omni-bottom-nav-bar')),
    );
    expect(size.height, 64 + 34 + 1); // +1 top border
  });

  testWidgets('bottom nav bar height is 64 without safe area',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: OmniBottomNavBar(
            selectedIndex: 2,
            accent: Colors.amber,
            onDestinationSelected: (_) {},
          ),
        ),
      ),
    );
    final size = tester.getSize(
      find.byKey(const ValueKey('omni-bottom-nav-bar')),
    );
    expect(size.height, 64 + 1); // +1 top border
    expect(find.text('影视'), findsOneWidget);
    expect(find.text('中枢'), findsOneWidget);
  });

  testWidgets('light mode unselected nav label is dark, not white',
      (tester) async {
    AppPalette.lightMode = true;
    addTearDown(() => AppPalette.lightMode = false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: OmniBottomNavBar(
            selectedIndex: 4,
            accent: Colors.red,
            onDestinationSelected: (_) {},
          ),
        ),
      ),
    );
    final label = tester.widget<Text>(find.text('影视'));
    expect(label.style?.color, AppPalette.textSecondary);
    expect(label.style?.color, isNot(Colors.white60));
  });
}
