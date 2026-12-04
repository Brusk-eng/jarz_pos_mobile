import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_speech.dart';

void main() {
  test('lang goes in the interpret body only when known', () {
    expect(buildInterpretPayload(text: 'hi', lang: 'en')['lang'], 'en');
    expect(buildInterpretPayload(text: 'hi').containsKey('lang'), isFalse);
    expect(buildInterpretPayload(text: 'hi', lang: '').containsKey('lang'), isFalse);
  });

  test('normalizeAssistantLang keeps only en / ar', () {
    expect(normalizeAssistantLang('en_US'), 'en');
    expect(normalizeAssistantLang('AR-EG'), 'ar');
    expect(normalizeAssistantLang('fr'), isNull);
    expect(normalizeAssistantLang(null), isNull);
  });

  test('each reply is read with the voice of its own script', () {
    expect(AssistantSpeech.languageFor('Made 40 Mango Medium'), 'en-US');
    expect(AssistantSpeech.languageFor('عملنا 40 مانجو'), 'ar-EG');
  });
}
