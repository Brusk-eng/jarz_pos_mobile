import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/order_calls/presentation/order_call_sync_host.dart';

UserRoles _roles(List<String> roles) => UserRoles(user: 'u@x', roles: roles);

void main() {
  group('tracksDeviceCalls: only branch staff phones upload their call log', () {
    test('plain branch staff account is tracked', () {
      expect(tracksDeviceCalls(_roles(['Jarz POS Staff'])), isTrue);
    });

    test('a production branch login (POS User, often Moderator) is tracked', () {
      expect(tracksDeviceCalls(_roles(['POS User'])), isTrue);
      expect(tracksDeviceCalls(_roles(['POS User', 'Moderator', 'Sales User'])), isTrue);
    });

    test('managers and line managers are never tracked (their own phones)', () {
      expect(tracksDeviceCalls(_roles(['POS User', 'POS Manager'])), isFalse);
      expect(tracksDeviceCalls(_roles(['POS User', 'JARZ line manager'])), isFalse);
      expect(tracksDeviceCalls(_roles(['Jarz POS Staff', 'JARZ Manager'])), isFalse);
      expect(tracksDeviceCalls(_roles(['Jarz POS Staff', 'JARZ line manager'])), isFalse);
      expect(tracksDeviceCalls(_roles(['Jarz POS Staff', 'System Manager'])), isFalse);
    });

    test('accounts without the staff role are not tracked', () {
      expect(tracksDeviceCalls(_roles(['Moderator'])), isFalse);
      expect(tracksDeviceCalls(_roles(const [])), isFalse);
    });
  });
}
