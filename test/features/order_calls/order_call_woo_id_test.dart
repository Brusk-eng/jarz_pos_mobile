import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/followups/data/models/followup_models.dart';
import 'package:jarz_pos/src/features/order_calls/order_call_models.dart';

Map<String, dynamic> _compliance(Map<String, dynamic> uncalled) => {
      'totals': <String, dynamic>{},
      'uncalled': [uncalled],
    };

void main() {
  group('UncalledOrder woo_order_id', () {
    UncalledOrder parse(Map<String, dynamic> row) =>
        CallCompliance.fromJson(_compliance(row)).uncalled.single;

    test('shows the Woo number when sent', () {
      final o = parse({'invoice': 'ACC-SINV-2026-00042', 'woo_order_id': 17901});
      expect(o.wooOrderId, 17901);
      expect(o.displayId, '#17901');
    });

    test('accepts a string id', () {
      expect(parse({'invoice': 'ACC-SINV-1', 'woo_order_id': '17901'}).displayId,
          '#17901');
    });

    test('missing, null and 0 fall back to the stripped invoice name', () {
      for (final row in [
        {'invoice': 'ACC-SINV-2026-00042'},
        {'invoice': 'ACC-SINV-2026-00042', 'woo_order_id': null},
        {'invoice': 'ACC-SINV-2026-00042', 'woo_order_id': 0},
      ]) {
        final o = parse(row);
        expect(o.wooOrderId, isNull);
        expect(o.displayId, '2026-00042');
      }
    });
  });

  group('DeviceCallRow woo ids', () {
    test('maps invoices to Woo numbers and tolerates absence', () {
      final withIds = DeviceCallRow.fromJson({
        'invoices': ['ACC-SINV-1', 'ACC-SINV-2'],
        'woo_order_ids': {'ACC-SINV-1': 500, 'ACC-SINV-2': 0},
      });
      expect(withIds.displayFor('ACC-SINV-1'), '#500');
      expect(withIds.displayFor('ACC-SINV-2'), '2');

      final old = DeviceCallRow.fromJson({
        'invoices': ['ACC-SINV-1'],
      });
      expect(old.displayFor('ACC-SINV-1'), '1');
    });
  });

  group('FollowupSentOrder.displayId', () {
    FollowupSentOrder make(Map<String, dynamic> j) =>
        FollowupSentOrder.fromJson(j);

    test('uses the Woo number with a hash', () {
      expect(make({'invoice': 'ACC-SINV-9', 'woo_order_id': 17901}).displayId,
          '#17901');
    });

    test('never shows the raw ACC-SINV name', () {
      expect(make({'invoice': 'ACC-SINV-9'}).displayId, '9');
      expect(make({'invoice': 'ACC-SINV-9', 'woo_order_id': '0'}).displayId,
          '9');
    });
  });
}
