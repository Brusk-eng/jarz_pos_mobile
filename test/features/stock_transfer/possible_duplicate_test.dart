import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/stock_transfer/data/stock_handover_models.dart';
import 'package:jarz_pos/src/features/stock_transfer/data/stock_transfer_service.dart';
import 'package:jarz_pos/src/features/stock_transfer/presentation/widgets/possible_duplicate_dialog.dart';

import '../../helpers/mock_services.dart';

const _respond = '/api/method/jarz_pos.api.stock_handover.respond';
const _submit = '/api/method/jarz_pos.api.transfer.submit_transfer';

final _dup = {
  'reference': 'HND-0001',
  'doctype': 'Jarz Stock Handover',
  'state': 'pending',
  'created_at': '2026-12-04T10:15:00',
  'posting_date': null,
  'by': 'a@x.com',
  'by_name': 'Ahmed',
  'items': [
    {'item_code': 'J1', 'item_name': 'Mango Jar', 'qty': 15},
  ],
};

void main() {
  group('TransferSubmitOutcome', () {
    test('parses needs_confirmation and duplicates', () {
      final o = TransferSubmitOutcome.fromJson({
        'ok': false,
        'needs_confirmation': true,
        'possible_duplicates': [_dup],
      });
      expect(o.needsConfirmation, isTrue);
      expect(o.possibleDuplicates.single.reference, 'HND-0001');
      expect(o.possibleDuplicates.single.isPending, isTrue);
      expect(o.possibleDuplicates.single.who, 'Ahmed');
      expect(o.possibleDuplicates.single.items.single.qty, 15);
    });

    test('old server shape has no confirmation', () {
      final o = TransferSubmitOutcome.fromJson({'ok': true, 'stock_entry': 'MAT-1'});
      expect(o.needsConfirmation, isFalse);
      expect(o.possibleDuplicates, isEmpty);
      expect(o.stockEntry, 'MAT-1');
    });

    test('odd duplicate fields never throw', () {
      final o = TransferSubmitOutcome.fromJson({
        'needs_confirmation': 1,
        'possible_duplicates': [
          {'items': 'bad', 'qty': null},
          'junk',
        ],
      });
      expect(o.needsConfirmation, isTrue);
      expect(o.possibleDuplicates.length, 1);
      expect(o.possibleDuplicates.single.items, isEmpty);
    });
  });

  group('StockTransferService check_duplicates', () {
    late MockDio dio;
    setUp(() => dio = MockDio());

    test('submitTransfer sends it only when asked', () async {
      dio.setResponse(_submit, {'message': {'ok': true}});
      final service = StockTransferService(dio);
      await service.submitTransfer(
        sourceWarehouse: 'A', targetWarehouse: 'B', lines: const [],
      );
      expect((dio.requestLog.last['data'] as Map).containsKey('check_duplicates'), isFalse);
      await service.submitTransfer(
        sourceWarehouse: 'A', targetWarehouse: 'B', lines: const [],
        direct: true, checkDuplicates: true,
      );
      expect((dio.requestLog.last['data'] as Map)['check_duplicates'], 1);
    });

    test('respond sends it only when asked and reports confirmation', () async {
      dio.setResponse(_respond, {
        'message': {'ok': false, 'needs_confirmation': true, 'possible_duplicates': [_dup]},
      });
      final service = StockTransferService(dio);
      final out = await service.respondToHandoverChecked(
        name: 'HND-2', action: 'confirm', checkDuplicates: true,
      );
      expect(out.needsConfirmation, isTrue);
      expect(out.handover, isNull);
      expect(out.possibleDuplicates.length, 1);
      expect((dio.requestLog.last['data'] as Map)['check_duplicates'], 1);

      dio.setResponse(_respond, {'message': {'ok': true}});
      final plain = await service.respondToHandoverChecked(name: 'HND-2', action: 'confirm');
      expect(plain.needsConfirmation, isFalse);
      expect((dio.requestLog.last['data'] as Map).containsKey('check_duplicates'), isFalse);
    });
  });

  group('PossibleDuplicateDialog', () {
    Future<void> open(WidgetTester t, {required bool confirming, Locale? locale}) async {
      await t.pumpWidget(MaterialApp(
        locale: locale,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showPossibleDuplicateDialog(
              ctx,
              duplicates: [PossibleDuplicate.fromJson(Map<String, dynamic>.from(_dup))],
              confirming: confirming,
            ),
            child: const Text('go'),
          ),
        ),
      ));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
    }

    testWidgets('send anyway closes the dialog', (t) async {
      await open(t, confirming: false);
      expect(find.text('This may already have been moved'), findsOneWidget);
      expect(find.text('HND-0001'), findsOneWidget);
      expect(find.textContaining('Mango Jar'), findsOneWidget);
      await t.tap(find.text('Send anyway'));
      await t.pumpAndSettle();
      expect(find.text('Send anyway'), findsNothing);
    });

    testWidgets('confirm label and cancel', (t) async {
      await open(t, confirming: true);
      expect(find.text('Confirm anyway'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(find.text('Confirm anyway'), findsNothing);
    });

    testWidgets('arabic strings', (t) async {
      await open(t, confirming: false, locale: const Locale('ar'));
      expect(find.text('ممكن يكون اتنقل قبل كده'), findsOneWidget);
      expect(find.text('إرسال على أي حال'), findsOneWidget);
    });
  });
}
