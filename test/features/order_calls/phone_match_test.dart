import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/order_calls/phone_match.dart';

void main() {
  group('phoneKey', () {
    test('all Egyptian formats reduce to the same 10 digits', () {
      for (final n in [
        '01012345678',
        '+201012345678',
        '00201012345678',
        '201012345678',
        '+20 101 234 5678',
        '010-1234-5678',
        '(010) 1234 5678',
      ]) {
        expect(phoneKey(n), '1012345678', reason: n);
      }
    });

    test('empty and non-digit input give an empty key', () {
      expect(phoneKey(null), '');
      expect(phoneKey(''), '');
      expect(phoneKey('abc'), '');
    });
  });

  group('phonesMatch', () {
    test('matches across formats', () {
      expect(phonesMatch('01012345678', '+201012345678'), isTrue);
      expect(phonesMatch('00201012345678', '010 1234 5678'), isTrue);
      expect(phonesMatch('201012345678', '01012345678'), isTrue);
    });

    test('different numbers do not match', () {
      expect(phonesMatch('01012345678', '01112345678'), isFalse);
      expect(phonesMatch('01012345678', '01012345679'), isFalse);
    });

    test('short or empty numbers never match', () {
      expect(phonesMatch('123', '123'), isFalse);
      expect(phonesMatch('', ''), isFalse);
      expect(phonesMatch(null, '01012345678'), isFalse);
    });
  });
}
