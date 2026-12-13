import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/shift/data/shift_repository.dart';
import 'package:jarz_pos/src/features/shift/models/shift_models.dart';
import 'package:jarz_pos/src/features/shift/presentation/widgets/shift_close_blockers_text.dart';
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

  group('ShiftCloseBlockers allowed / carried', () {
    test('absent keys (older server) parse to empty', () {
      final blockers = ShiftCloseBlockers.parse(_fullBlockers());
      expect(blockers.allowed.isEmpty, isTrue);
      expect(blockers.allowed.count, 0);
      expect(blockers.allowed.items, isEmpty);
      expect(blockers.allowed.byName, isNull);
      expect(blockers.allowed.at, isNull);
      expect(blockers.carried.isEmpty, isTrue);
      expect(blockers.carried.items, isEmpty);
      expect(ShiftCloseBlockers.none.allowed.isEmpty, isTrue);
      expect(ShiftCloseBlockers.none.carried.isEmpty, isTrue);
    });

    test('present keys keep every field', () {
      final blockers = ShiftCloseBlockers.parse({
        'enabled': true,
        'blocked': false,
        'total': 0,
        'categories': const [],
        'allowed': {
          'count': 2,
          'items': [
            {
              'key': 'payment_receipts',
              'ref': 'PPR-1',
              'label': 'Mona',
              'detail': '350 InstaPay',
              'since': '2026-12-08 22:15:00',
              'invoice': 'ACC-SINV-9',
            },
            {'key': 'negative_stock', 'ref': 'JAR-LOTUS', 'label': 'Lotus Jar'},
          ],
          'by': 'belal@example.com',
          'by_name': 'Belal',
          'at': '2026-12-09T00:40:00',
          'reason': 'Receipt confirmed by phone',
        },
        'carried': {
          'count': 1,
          'items': [
            {'ref': 'ACC-SINV-12', 'label': 'Omar', 'detail': '420 Kashier'},
          ],
        },
      });

      expect(blockers.blocked, isFalse);
      final allowed = blockers.allowed;
      expect(allowed.isEmpty, isFalse);
      expect(allowed.count, 2);
      expect(allowed.by, 'belal@example.com');
      expect(allowed.byName, 'Belal');
      expect(allowed.byLabel, 'Belal');
      expect(allowed.at, DateTime(2026, 12, 9, 0, 40));
      expect(allowed.reason, 'Receipt confirmed by phone');
      expect(allowed.items.map((e) => e.key), ['payment_receipts', 'negative_stock']);
      expect(allowed.items.first.item.ref, 'PPR-1');
      expect(allowed.items.first.item.invoice, 'ACC-SINV-9');
      expect(allowed.items.first.item.since, DateTime(2026, 12, 8, 22, 15));

      expect(blockers.carried.count, 1);
      expect(blockers.carried.items.single.ref, 'ACC-SINV-12');
      expect(blockers.carried.items.single.detail, '420 Kashier');
    });

    test('malformed values fall back without throwing', () {
      final blockers = ShiftCloseBlockers.parse({
        ..._fullBlockers(),
        'allowed': {
          'count': 'two',
          'items': ['oops', 7, null, {'ref': 'PPR-1'}],
          'by': null,
          'by_name': '',
          'at': 'not a date',
          'reason': '  ',
        },
        'carried': 'oops',
      });
      final allowed = blockers.allowed;
      // A non-numeric count falls back to the item count.
      expect(allowed.count, 1);
      expect(allowed.items.single.item.ref, 'PPR-1');
      expect(allowed.items.single.key, '');
      expect(allowed.by, isNull);
      expect(allowed.byName, isNull);
      expect(allowed.byLabel, '');
      expect(allowed.at, isNull);
      expect(allowed.reason, isNull);
      expect(blockers.carried.isEmpty, isTrue);

      final other = ShiftCloseBlockers.parse({
        ..._fullBlockers(),
        'allowed': const [],
        'carried': {'count': '3', 'items': 'nope'},
      });
      expect(other.allowed.isEmpty, isTrue);
      expect(other.carried.count, 3);
      expect(other.carried.items, isEmpty);
    });

    test('allow_shift_close result parses', () {
      final result = AllowShiftCloseResult.fromJson({
        'success': true,
        'opening_entry': 'POS-OPN-7',
        'pos_profile': 'Dokki',
        'allowed_count': 2,
        'allowed_by': 'belal@example.com',
        'allowed_by_name': 'Belal',
        'allowed_at': '2026-12-09T00:40:00',
        'close_blockers': {
          'enabled': true,
          'blocked': false,
          'total': 0,
          'categories': const [],
          'allowed': {'count': 2, 'by_name': 'Belal'},
        },
      });
      expect(result.openingEntry, 'POS-OPN-7');
      expect(result.allowedCount, 2);
      expect(result.allowedByName, 'Belal');
      expect(result.allowedAt, DateTime(2026, 12, 9, 0, 40));
      expect(result.closeBlockers.blocked, isFalse);
      expect(result.closeBlockers.allowed.count, 2);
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

  group('undelivered_orders blocker category', () {
    test('parses undelivered_orders category from close_blockers', () {
      final blockers = ShiftCloseBlockers.parse({
        'enabled': true,
        'blocked': true,
        'total': 1,
        'categories': [
          {
            'key': 'undelivered_orders',
            'count': 1,
            'items': [
              {
                'ref': 'ACC-SINV-2026-20872',
                'label': '#23714 · Ali',
                'detail': 'Recieved · 2026-12-13 14:30',
                'since': '2026-12-13T14:30:00',
                'invoice': 'ACC-SINV-2026-20872',
              },
            ],
          },
        ],
      });
      expect(blockers.blocked, isTrue);
      expect(blockers.openCategories.single.key, ShiftCloseBlockerCategory.undeliveredOrders);
      expect(blockers.openCategories.single.items.single.invoice, 'ACC-SINV-2026-20872');
    });

    testWidgets('shiftCloseBlockerTitle localizes undelivered_orders in en and ar', (tester) async {
      String? enTitle;
      String? arTitle;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              enTitle = shiftCloseBlockerTitle(context, ShiftCloseBlockerCategory.undeliveredOrders);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              arTitle = shiftCloseBlockerTitle(context, ShiftCloseBlockerCategory.undeliveredOrders);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(enTitle, 'Undelivered orders');
      expect(arTitle, 'طلبات لم تُسلَّم');
    });
  });
}
