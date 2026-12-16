import 'package:flutter/widgets.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Text-to-speech helper tuned for older adults: slower, clear pacing and safe
/// fallback in headless widget tests or unsupported platforms.
class VoiceService {
  static final VoiceService instance = VoiceService._();
  VoiceService._();

  FlutterTts? _tts;
  bool _initialized = false;
  bool _muted = false;

  bool get isMuted => _muted;

  bool get _isTestEnvironment =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  void setMuted(bool muted) {
    _muted = muted;
    if (muted) {
      stop();
    }
  }

  Future<void> _ensureInit() async {
    if (_initialized || _isTestEnvironment) return;
    try {
      final tts = FlutterTts();
      await tts.setLanguage('en-US');
      await tts.setSpeechRate(0.45);
      await tts.setPitch(1.0);
      await tts.setVolume(1.0);
      _tts = tts;
      _initialized = true;
    } catch (_) {
      _tts = null;
    }
  }

  Future<void> speak(String text) async {
    if (_muted || text.trim().isEmpty || _isTestEnvironment) return;
    try {
      await _ensureInit();
      await _tts?.stop();
      await _tts?.speak(text);
    } catch (_) {
      // Ignore TTS channel failures so UI remains responsive
    }
  }

  Future<void> stop() async {
    if (_isTestEnvironment) return;
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
