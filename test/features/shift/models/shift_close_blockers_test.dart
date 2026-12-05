import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/shift/data/shift_repository.dart';
import 'package:jarz_pos/src/features/shift/models/shift_models.dart';
import 'package:jarz_pos/src/features/shift_monitor/models/shift_monitor_models.dart';

Map<String, dynamic> _fullBlockers() => {
      'enabled': true,
      'blocked': true,
      'total': 5,
      'categories': [
        {
          'key': 'negative_stock',
          'count': 2,
          'items': [
            {
              'ref': 'JAR-LOTUS',
              'label': 'Lotus Jar',
              'detail': '-3',
              'since': '2026-12-05 13:10:00',
              'invoice': null,
            },
            {'ref': 'JAR-NUT', 'label': 'Nutella Jar', 'detail': '-1', 'since': null},
          ],
        },
        {
          'key': 'stock_movements',
          'count': 1,
          'items': [
            {
              'ref': 'HND-0001',
              'label': 'Factory → Dokki',
              'detail': 'send · receiver',
              'since': '2026-12-04T22:00:00',
            },
          ],
        },
        {'key': 'drawer_expenses', 'count': 0, 'items': []},
        {
          'key': 'payment_receipts',
          'count': 2,
          'items': [
            {'ref': 'PPR-1', 'label': 'Mona', 'detail': '350 InstaPay', 'invoice': 'ACC-SINV-9'},
            {'ref': 'PPR-2', 'label': 'Ali', 'detail': '120 Wallet', 'invoice': 'ACC-SINV-10'},
          ],
        },
        {'key': 'online_payments', 'count': 0, 'items': []},
      ],
    };

void main() {
  group('ShiftCloseBlockers parsing', () {
    test('a summary without close_blockers (older server) is not blocked', () {
      final summary = ShiftSummary.fromJson(const {
        'opening_entry': 'POS-OPN-1',
        'status': 'Open',
      });
      expect(summary.closeBlockers.blocked, isFalse);
      expect(summary.closeBlockers.total, 0);
      expect(summary.closeBlockers.openCategories, isEmpty);
    });

    test('null or a non-map close_blockers is not blocked', () {
      expect(ShiftCloseBlockers.parse(null).blocked, isFalse);
      expect(ShiftCloseBlockers.parse('oops').blocked, isFalse);
      expect(ShiftCloseBlockers.parse(const []).blocked, isFalse);
    });

    test('an empty, unblocked payload lists nothing', () {
      final blockers = ShiftCloseBlockers.parse({
        'enabled': true,
        'blocked': false,
        'total': 0,
        'categories': [
          for (final key in const [
            'negative_stock',
            'stock_movements',
            'drawer_expenses',
            'payment_receipts',
            'online_payments',
          ])
            {'key': key, 'count': 0, 'items': []},
        ],
      });
      expect(blockers.enabled, isTrue);
      expect(blockers.blocked, isFalse);
      expect(blockers.categories, hasLength(5));
      expect(blockers.openCategories, isEmpty);
    });

    test('the emergency switch reports enabled false and never blocks', () {
      final blockers = ShiftCloseBlockers.parse({
        ..._fullBlockers(),
        'enabled': false,
        'blocked': false,
      });
      expect(blockers.enabled, isFalse);
      expect(blockers.blocked, isFalse);
      // The open items are still readable for information.
      expect(blockers.total, 5);
    });

    test('a full payload keeps order, counts and every item field', () {
      final summary = ShiftSummary.fromJson({
        'opening_entry': 'POS-OPN-1',
        'status': 'Open',
        'close_blockers': _fullBlockers(),
      });
      final blockers = summary.closeBlockers;

      expect(blockers.blocked, isTrue);
      expect(blockers.total, 5);
      expect(blockers.categories.map((c) => c.key), [
        'negative_stock',
        'stock_movements',
        'drawer_expenses',
        'payment_receipts',
        'online_payments',
      ]);
      expect(blockers.openCategories.map((c) => c.key),
          ['negative_stock', 'stock_movements', 'payment_receipts']);

      final negative = blockers.categories.first;
      expect(negative.count, 2);
      expect(negative.items.first.ref, 'JAR-LOTUS');
      expect(negative.items.first.label, 'Lotus Jar');
      expect(negative.items.first.detail, '-3');
      expect(negative.items.first.since, DateTime(2026, 12, 5, 13, 10));
      expect(negative.items.first.invoice, isNull);
      expect(negative.items.last.since, isNull);

      final receipts = blockers.categories[3];
      expect(receipts.items.first.invoice, 'ACC-SINV-9');
    });

    test('the force-close preview parses close_blockers too', () {
      final preview = ForceClosePreview.fromJson({
        'opening_entry': 'POS-OPN-1',
        'pos_profile': 'Dokki',
        'user': 'cashier@example.com',
        'modes_of_payment': ['Cash'],
        'close_blockers': _fullBlockers(),
      });
      expect(preview.closeBlockers.blocked, isTrue);
      expect(preview.closeBlockers.total, 5);

      final old = ForceClosePreview.fromJson(const {
        'opening_entry': 'POS-OPN-1',
        'pos_profile': 'Dokki',
        'user': 'cashier@example.com',
      });
      expect(old.closeBlockers.blocked, isFalse);
    });
  });

  group('mapShiftCloseError', () {
    DioException refusal(String title, String message) {
      final options = RequestOptions(path: '/api/method/jarz_pos.api.shift.end_shift');
      return DioException(
        requestOptions: options,
        type: DioExceptionType.badResponse,
        response: Response(
          requestOptions: options,
          statusCode: 417,
          data: {
            'exc_type': 'ValidationError',
            '_server_messages': jsonEncode([
              jsonEncode({'message': message, 'title': title, 'indicator': 'red'}),
            ]),
          },
        ),
      );
    }

    test('a "Shift Close Blocked" refusal becomes the bare title', () {
      final error = mapShiftCloseError(
        refusal('Shift Close Blocked', 'Negative stock: 2, Payment receipts: 1'),
      );
      expect(error.toString(), 'Exception: Shift Close Blocked');
      expect(isShiftCloseBlockedError(error), isTrue);
    });

    test('any other refusal keeps the server message', () {
      final error = mapShiftCloseError(
        refusal('Not Allowed', 'Only the opener can close this shift'),
      );
      expect(error.toString(), 'Exception: Only the opener can close this shift');
      expect(isShiftCloseBlockedError(error), isFalse);
    });
  });
}
