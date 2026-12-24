import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:omniverse/widgets/shared_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('v1.1.2 audiobook mini bar close', () {
    const book = BookItem(
      id: 'b1',
      title: '测试书',
      author: '作者',
      category: '都市',
      intro: '',
      sourceName: '测试源',
      paletteStart: 0,
      paletteEnd: 0,
      chapters: [],
    );

    test('dismissAudiobook clears the book so the bar hides', () async {
      final state = AppState();
      state.currentSection = AppSection.novels;
      state.activeListeningBook = book;
      state.isAudiobookPlaying = true;
      expect(miniPlayerVisible(state), isTrue);

      await state.dismissAudiobook();

      expect(state.isAudiobookPlaying, isFalse);
      expect(state.activeListeningBook, isNull);
      expect(miniPlayerVisible(state), isFalse);
    });

    test('tts rate multiplier maps and clamps to iOS ceiling', () {
      final state = AppState();
      expect(state.ttsRateMultiplier, 1.0);
      state.setTtsRateMultiplier(1.5);
      expect(state.ttsRateMultiplier, 1.5);
      expect(state.ttsConfig.rate, closeTo(0.78, 0.001));
      state.setTtsRateMultiplier(3.0);
      expect(state.ttsRateMultiplier, 1.9);
      expect(state.ttsConfig.rate, lessThanOrEqualTo(1.0));
      state.setTtsRateMultiplier(0.1);
      expect(state.ttsRateMultiplier, 0.5);
    });

    test('stopAudiobook alone keeps the paused bar (pause semantics)',
        () async {
      final state = AppState();
      state.currentSection = AppSection.novels;
      state.activeListeningBook = book;
      state.isAudiobookPlaying = true;

      await state.stopAudiobook();

      expect(state.isAudiobookPlaying, isFalse);
      expect(state.activeListeningBook, isNotNull);
    });
  });
}
