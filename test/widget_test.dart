
import 'package:flutter_test/flutter_test.dart';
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

    await tester.tap(find.text('小说').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('书架还是空的'), findsOneWidget);

    await tester.tap(find.text('IPTV').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('还没有频道'), findsOneWidget);

    await tester.tap(find.text('中枢').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('弹幕'), findsNothing);
    expect(find.text('0'), findsWidgets); // stats start at zero
    state.dispose();
  });
}
