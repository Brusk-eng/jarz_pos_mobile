import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads the assistant's short replies out loud (Release 2). A thin wrapper
/// over `flutter_tts` so tests (and the notifier) deal with two methods only.
class AssistantSpeech {
  AssistantSpeech({FlutterTts? tts}) : _tts = tts;

  FlutterTts? _tts;
  bool _ready = false;

  static final RegExp _arabicLetter = RegExp(r'[؀-ۿ]');

  /// `ar-EG` when [text] has Arabic letters, else `en-US`.
  static String languageFor(String text) =>
      _arabicLetter.hasMatch(text) ? 'ar-EG' : 'en-US';

  Future<FlutterTts> _engine() async {
    final tts = _tts ??= FlutterTts();
    if (!_ready) {
      _ready = true;
      try {
        // `speak` then completes when the sentence is done, so a list of
        // sentences can be read one after the other.
        await tts.awaitSpeakCompletion(true);
      } catch (_) {}
    }
    return tts;
  }

  /// Speaks [text] and completes when it has been read (or failed: speech is
  /// a convenience and never throws into the screen).
  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    try {
      final tts = await _engine();
      await tts.setLanguage(languageFor(text));
      await tts.speak(text);
    } catch (e) {
      debugPrint('AssistantSpeech.speak failed: $e');
    }
  }

  Future<void> stop() async {
    final tts = _tts;
    if (tts == null) return;
    try {
      await tts.stop();
    } catch (_) {}
  }
}

/// The speaker toggle, remembered per device. Null = the user never chose.
class AssistantSpeakerStore {
  const AssistantSpeakerStore();

  static const key = 'assistant_speaker_enabled';

  Future<bool?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(key);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, enabled);
    } catch (_) {}
  }
}

final assistantSpeechProvider = Provider<AssistantSpeech>((ref) {
  return AssistantSpeech();
});

final assistantSpeakerStoreProvider = Provider<AssistantSpeakerStore>((ref) {
  return const AssistantSpeakerStore();
});
