import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import '../models/media_models.dart';

/// Unified TTS audiobook service wrapping native iOS AVSpeechSynthesizer &
/// Web Speech API via flutter_tts, with graceful fallback timer for headless tests.
class TtsService {
  final FlutterTts _tts = FlutterTts();
  bool _initialized = false;
  bool _isSpeaking = false;
  Timer? _fallbackTimer;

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
    return const [
      '系统默认中文声线 (zh-CN)',
      '晓晓风格 · 温柔叙事 (Edge-TTS 预设)',
      '云希风格 · 清澈男声 (Edge-TTS 预设)',
      '粤语女声 (zh-HK)',
      '台湾国语 (zh-TW)',
    ];
  }

  Future<void> applyConfig(TtsConfig config) async {
    await _ensureInit(config);
    try {
      await _tts.setLanguage(config.language);
      await _tts.setSpeechRate(config.rate);
      await _tts.setPitch(config.pitch);
      await _tts.setVolume(config.volume);
    } catch (_) {}
  }

  Future<void> speakParagraph(
    String text, {
    required TtsConfig config,
    VoidCallback? onComplete,
  }) async {
    await stop();
    await applyConfig(config);
    _isSpeaking = true;

    try {
      _tts.setCompletionHandler(() {
        _isSpeaking = false;
        onComplete?.call();
      });
      final result = await _tts.speak(text);
      if (result == 0) {
        _startFallbackProgress(text, config.rate, onComplete);
      }
    } catch (_) {
      _startFallbackProgress(text, config.rate, onComplete);
    }
  }

  void _startFallbackProgress(
    String text,
    double rate,
    VoidCallback? onComplete,
  ) {
    final estSeconds = ((text.length / 6.5) / (rate.clamp(0.3, 1.5) * 1.6))
        .clamp(2.5, 22.0);
    _fallbackTimer?.cancel();
    _fallbackTimer = Timer(Duration(milliseconds: (estSeconds * 1000).round()), () {
      _isSpeaking = false;
      onComplete?.call();
    });
  }

  Future<void> stop() async {
    _fallbackTimer?.cancel();
    _isSpeaking = false;
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
