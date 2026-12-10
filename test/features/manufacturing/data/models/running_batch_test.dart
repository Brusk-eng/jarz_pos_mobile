import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/manufacturing/data/models/running_batch.dart';

void main() {
  group('RunningBatch.usesJarLabel', () {
    test('defaults to false when the server does not send it', () {
      final batch = RunningBatch.fromJson({'name': 'WO-1'});
      expect(batch.usesJarLabel, isFalse);
    });

    test('reads a bool', () {
      expect(
        RunningBatch.fromJson({'name': 'WO-1', 'uses_jar_label': true})
            .usesJarLabel,
        isTrue,
      );
      expect(
        RunningBatch.fromJson({'name': 'WO-1', 'uses_jar_label': false})
            .usesJarLabel,
        isFalse,
      );
    });

    test('reads a Frappe 0/1 check value', () {
      expect(
        RunningBatch.fromJson({'name': 'WO-1', 'uses_jar_label': 1})
            .usesJarLabel,
        isTrue,
      );
      expect(
        RunningBatch.fromJson({'name': 'WO-1', 'uses_jar_label': 0})
            .usesJarLabel,
        isFalse,
      );
    });
  });

  group('FinishBatchResult labels', () {
    test('an older response reads as nothing returned and no error', () {
      final result = FinishBatchResult.fromJson({'work_order': 'WO-1'});
      expect(result.unlabelledQty, 0);
      expect(result.labelsReturned, isEmpty);
      expect(result.labelsReturnedQty, 0);
      expect(result.hasLabelsReturnError, isFalse);
    });

    test('sums labels returned across items', () {
      final result = FinishBatchResult.fromJson({
        'work_order': 'WO-1',
        'unlabelled_qty': 12,
        'labels_returned': [
          {'item_code': 'JAR-LABEL-M', 'qty': 12},
          {'item_code': 'LID-STICKER', 'qty': 12.0},
        ],
      });
      expect(result.unlabelledQty, 12);
      expect(result.labelsReturnedQty, 24);
      expect(result.hasLabelsReturnError, isFalse);
    });

    test('carries the return error', () {
      final result = FinishBatchResult.fromJson({
        'work_order': 'WO-1',
        'unlabelled_qty': 5,
        'labels_return_error': 'Insufficient stock in WIP',
      });
      expect(result.hasLabelsReturnError, isTrue);
      expect(result.labelsReturnError, 'Insufficient stock in WIP');
    });
  });
}
