import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import '../models/media_models.dart';

/// Unified TTS audiobook service wrapping native iOS AVSpeechSynthesizer &
/// Web Speech API via flutter_tts, with graceful fallback timer for headless tests.
class TtsService {
  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;
  bool _isSpeaking = false;

  bool get isSpeaking => _isSpeaking;

  Future<void> _ensureInit(TtsConfig config) async {
    if (_initialized) return;
    _initialized = true;
    try {
      await _tts.setLanguage(config.language);
      await _tts.setSpeechRate(config.rate);
      await _tts.setPitch(config.pitch);
      await _tts.setVolume(config.volume);
    } catch (e) {
      debugPrint('TTS init fallback: $e');
    }
  }

  Future<List<String>> fetchVoices() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is List) {
        final zhVoices = <String>[];
        for (final v in raw) {
          if (v is Map) {
            final name = v['name']?.toString() ?? '';
            final locale = v['locale']?.toString() ?? '';
            if (locale.toLowerCase().startsWith('zh') && name.isNotEmpty) {
              zhVoices.add('$name ($locale)');
            }
          }
        }
        if (zhVoices.isNotEmpty) return zhVoices.take(12).toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<void> applyConfig(TtsConfig config) async {
    await _ensureInit(config);
    try {
      await _tts.setLanguage(config.language);
      await _tts.setSpeechRate(config.rate);
      await _tts.setPitch(config.pitch);
      await _tts.setVolume(config.volume);
      final m = RegExp(r'^(.*) \(([^)]+)\)$').firstMatch(config.voiceName);
      if (m != null) {
        await _tts.setVoice({'name': m.group(1)!, 'locale': m.group(2)!});
      }
    } catch (_) {}
  }

  Future<void> speakParagraph(
    String text, {
    required TtsConfig config,
    VoidCallback? onComplete,
    VoidCallback? onError,
  }) async {
    await stop();
    await applyConfig(config);
    _isSpeaking = true;

    try {
      _tts.setCompletionHandler(() {
        _isSpeaking = false;
        onComplete?.call();
      });
      _tts.setErrorHandler((msg) {
        _isSpeaking = false;
        onError?.call();
      });
      final result = await _tts.speak(text);
      if (result == 0) {
        _isSpeaking = false;
        onError?.call();
      }
    } catch (_) {
      _isSpeaking = false;
      onError?.call();
    }
  }


  Future<void> stop() async {
    _isSpeaking = false;
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
