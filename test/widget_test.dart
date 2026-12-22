import 'package:flutter_test/flutter_test.dart';
import 'package:omniverse/main.dart';

void main() {
  testWidgets('OmniVerse renders all 5 top-level navigation sections', (
    tester,
  ) async {
    await tester.pumpWidget(const OmniVerseApp());
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('影视'), findsWidgets);
    expect(find.text('音乐'), findsWidgets);
    expect(find.text('小说'), findsWidgets);
    expect(find.text('IPTV'), findsWidgets);
    expect(find.text('中枢'), findsWidgets);

    // Switch to Music tab and verify style switcher exists
    await tester.tap(find.text('音乐').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Spotify'), findsWidgets);
    expect(find.text('Apple Music'), findsWidgets);
    expect(find.text('Tidal'), findsWidgets);

    // Switch to Novels tab
    await tester.tap(find.text('小说').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('星幕书城'), findsOneWidget);

    // Switch to IPTV tab
    await tester.tap(find.text('IPTV').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('IPTV 电视墙'), findsOneWidget);
  });
}
