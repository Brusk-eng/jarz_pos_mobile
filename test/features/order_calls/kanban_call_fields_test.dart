import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/kanban/models/kanban_models.dart';

Map<String, dynamic> base() => {
      'name': 'SINV-1',
      'invoice_id_short': 'SINV-1',
      'customer_name': 'Test',
      'customer': 'Test',
      'territory': 'Cairo',
      'required_delivery_datetime': '2026-12-04 10:00:00',
      'status': 'Received',
      'posting_date': '2026-12-04',
      'grand_total': 100,
      'net_total': 100,
      'total_taxes_and_charges': 0,
      'full_address': '',
      'items': [],
    };

void main() {
  test('missing call fields default to 0 / null / false', () {
    final c = InvoiceCard.fromJson(base());
    expect(c.callCount, 0);
    expect(c.answeredCallCount, 0);
    expect(c.lastCallAt, isNull);
    expect(c.lastCallAnswered, isFalse);
  });

  test('call fields parse and round-trip', () {
    final c = InvoiceCard.fromJson({
      ...base(),
      'call_count': 3,
      'answered_call_count': '1',
      'last_call_at': '2026-12-04T09:30:00',
      'last_call_answered': true,
    });
    expect(c.callCount, 3);
    expect(c.answeredCallCount, 1);
    expect(c.lastCallAt, '2026-12-04T09:30:00');
    expect(c.lastCallAnswered, isTrue);
    final j = c.toJson();
    expect(j['call_count'], 3);
    expect(j['last_call_answered'], true);
    expect(c.copyWith(callCount: 5).callCount, 5);
  });
}
