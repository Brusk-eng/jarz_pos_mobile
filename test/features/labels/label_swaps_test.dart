import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/constants/api_endpoints.dart';
import 'package:jarz_pos/src/features/labels/data/labels_repository.dart';
import 'package:jarz_pos/src/features/labels/models/label_models.dart';
import 'package:jarz_pos/src/features/labels/presentation/widgets/label_sheets.dart';

import '../../helpers/mock_services.dart';

void main() {
  group('dashboard swaps_this_month', () {
    test('parses qty and value', () {
      final dashboard = LabelDashboard.fromJson({
        'summary': {},
        'labels': [
          {'name': 'LBL-1', 'customer': 'C1', 'swapped_qty_month': 7},
        ],
        'swaps_this_month': {'qty': 12, 'value': 30.5},
      });

      expect(dashboard.swapsThisMonth.qty, 12);
      expect(dashboard.swapsThisMonth.value, 30.5);
      expect(dashboard.swapsThisMonth.hasAny, isTrue);
      expect(dashboard.labels.single.swappedQtyMonth, 7);
    });

    test('missing on an older server reads as zero', () {
      final dashboard = LabelDashboard.fromJson({
        'summary': {},
        'labels': [
          {'name': 'LBL-1', 'customer': 'C1'},
        ],
      });

      expect(dashboard.swapsThisMonth.qty, 0);
      expect(dashboard.swapsThisMonth.hasAny, isFalse);
      expect(dashboard.labels.single.swappedQtyMonth, 0);
      expect(const LabelDashboard.empty().swapsThisMonth.hasAny, isFalse);
    });
  });

  test('label detail parses swaps', () {
    final label = CustomerLabel.fromJson({
      'name': 'LBL-1',
      'customer': 'C1',
      'swaps': [
        {
          'name': 'SWP-1',
          'posting_date': '2026-12-09',
          'qty': '3',
          'value': 7.5,
          'our_label_item': 'JAR-LABEL-M',
          'remarks': 'Cafe X',
          'owner': 'rep@example.com',
        },
      ],
    });

    final swap = label.swaps.single;
    expect(swap.name, 'SWP-1');
    expect(swap.postingDate, DateTime(2026, 12, 9));
    expect(swap.qty, 3);
    expect(swap.value, 7.5);
    expect(swap.ourLabelItem, 'JAR-LABEL-M');
    expect(swap.remarks, 'Cafe X');
    expect(swap.owner, 'rep@example.com');
  });

  group('repository', () {
    test('record_label_swap sends label, qty and the request id', () async {
      final dio = MockDio();
      dio.setResponse(ApiEndpoints.recordLabelSwap, {
        'message': {
          'name': 'SWP-9',
          'label': 'LBL-1',
          'qty': 4,
          'our_label_item': 'JAR-LABEL-M',
          'unit_cost': 2.5,
          'value': 10,
          'posting_date': '2026-12-10',
          'deduplicated': 1,
        },
      });

      final result = await LabelsRepository(dio).recordLabelSwap(
        label: 'LBL-1',
        qty: 4,
        clientRequestId: 'req-1',
      );

      final payload = dio.requestLog
          .firstWhere((r) => r['path'] == ApiEndpoints.recordLabelSwap)['data']
          as Map;
      expect(payload['label'], 'LBL-1');
      expect(payload['qty'], 4);
      expect(payload['client_request_id'], 'req-1');
      expect(payload.containsKey('posting_date'), isFalse);
      expect(payload.containsKey('remarks'), isFalse);

      expect(result.name, 'SWP-9');
      expect(result.qty, 4);
      expect(result.value, 10);
      expect(result.unitCost, 2.5);
      expect(result.deduplicated, isTrue);
    });

    test('delete_label_swap sends the record name', () async {
      final dio = MockDio();
      dio.setResponse(ApiEndpoints.deleteLabelSwap, {'message': {'ok': 1}});

      await LabelsRepository(dio).deleteLabelSwap('SWP-9');

      final payload = dio.requestLog
          .firstWhere((r) => r['path'] == ApiEndpoints.deleteLabelSwap)['data']
          as Map;
      expect(payload['name'], 'SWP-9');
    });
  });

  group('swap request ids', () {
    test('a retry of the same label and qty reuses the id', () {
      final ids = LabelSwapRequestIds();
      final first = ids.idFor('LBL-1', 2);
      expect(ids.idFor('LBL-1', 2), first);
    });

    test('a different qty, a different label, or a success gets a new id', () {
      final ids = LabelSwapRequestIds();
      final first = ids.idFor('LBL-1', 2);
      final otherQty = ids.idFor('LBL-1', 3);
      expect(otherQty, isNot(first));
      expect(ids.idFor('LBL-2', 3), isNot(otherQty));

      final beforeClear = ids.idFor('LBL-2', 3);
      ids.clear();
      expect(ids.idFor('LBL-2', 3), isNot(beforeClear));
    });
  });
}
