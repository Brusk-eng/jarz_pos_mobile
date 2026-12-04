import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// Reads the assistant's short replies out loud, in the voice of the reply's
/// language (`lang`: "en" or "ar"). Speech is a convenience: it never throws
/// into the screen. Tests override [studioAssistantSpeechProvider].
class StudioAssistantSpeech {
  StudioAssistantSpeech({FlutterTts? tts}) : _tts = tts;

  FlutterTts? _tts;
  bool _ready = false;

  /// The TTS locale for a reply language.
  static String localeFor(String? lang) => lang == 'en' ? 'en-US' : 'ar-EG';

  Future<FlutterTts> _engine() async {
    final tts = _tts ??= FlutterTts();
    if (!_ready) {
      _ready = true;
      try {
        await tts.awaitSpeakCompletion(true);
      } catch (_) {}
    }
    return tts;
  }

  Future<void> speak(String text, {String? lang}) async {
    if (text.trim().isEmpty) return;
    try {
      final tts = await _engine();
      await tts.setLanguage(localeFor(lang));
      await tts.speak(text);
    } catch (e) {
      debugPrint('StudioAssistantSpeech.speak failed: $e');
    }
  }

  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}

final studioAssistantSpeechProvider = Provider<StudioAssistantSpeech>(
  (ref) => StudioAssistantSpeech(),
);
