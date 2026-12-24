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
