import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/widgets/ofd_shortage_dialog.dart';

const _preview = <String, dynamic>{
  'success': true,
  'requires_shortage_reason': true,
  'preview': {
    'approvable_shortages': [
      {
        'item_code': 'JAR-LOTUS',
        'item_name': 'Lotus Jar',
        'required_qty': 2,
        'available_qty': 0,
        'warehouse': 'Dokki - J',
      },
    ],
  },
};

/// Pumps a button that opens the dialog and records what it returned.
Future<List<OfdShortageDecision>> _pump(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  bool isTrip = false,
}) async {
  final results = <OfdShortageDecision>[];
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              results.add(await showOfdShortageDialog(context, _preview, isTrip: isTrip));
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return results;
}

void main() {
  group('showOfdShortageDialog', () {
    testWidgets('lists each short item with what the branch has and what is needed',
        (tester) async {
      await _pump(tester);

      expect(find.text('Item short in this branch'), findsOneWidget);
      expect(find.text('Lotus Jar: in branch 0, needed 2'), findsOneWidget);
      expect(find.text('I have it physically'), findsOneWidget);
      expect(find.text("I don't have it, edit the order"), findsOneWidget);
    });

    testWidgets('"I have it" + a cause returns that cause with an empty note',
        (tester) async {
      final results = await _pump(tester);

      await tester.tap(find.byKey(const Key('ofdShortageHaveIt')));
      await tester.pumpAndSettle();
      expect(find.text('Managers will get an alert about this dispatch.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('ofdShortageCause_received_not_entered')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ofdShortageSend')));
      await tester.pumpAndSettle();

      expect(results, hasLength(1));
      final decision = results.single;
      expect(decision.choice, OfdShortageChoice.approved);
      expect(decision.approval?.cause, OfdShortageCauses.receivedNotEntered);
      expect(decision.approval?.note, '');
      // An older server still demands a reason, so an empty note is worded.
      expect(decision.approval?.reason, isNotEmpty);

      final clearance = OfdDispatchClearance(decision.approval);
      expect(clearance.shortageApproved, isTrue);
      expect(clearance.shortageCause, 'received_not_entered');
    });

    testWidgets('sending without a cause asks for one', (tester) async {
      final results = await _pump(tester);

      await tester.tap(find.byKey(const Key('ofdShortageHaveIt')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ofdShortageSend')));
      await tester.pumpAndSettle();

      expect(find.text('Pick a reason'), findsOneWidget);
      expect(results, isEmpty);
    });

    testWidgets('"other" needs a note of at least 3 letters', (tester) async {
      final results = await _pump(tester);

      await tester.tap(find.byKey(const Key('ofdShortageHaveIt')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ofdShortageCause_other')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('ofdShortageNote')), 'ab');
      await tester.tap(find.byKey(const Key('ofdShortageSend')));
      await tester.pumpAndSettle();
      expect(find.text('Write at least 3 letters'), findsOneWidget);
      expect(results, isEmpty);

      await tester.enterText(find.byKey(const Key('ofdShortageNote')), 'borrowed from Zayed');
      await tester.tap(find.byKey(const Key('ofdShortageSend')));
      await tester.pumpAndSettle();

      expect(results.single.choice, OfdShortageChoice.approved);
      expect(results.single.approval,
          const OfdShortageApproval(cause: 'other', note: 'borrowed from Zayed'));
      expect(results.single.approval?.reason, 'borrowed from Zayed');
    });

    testWidgets('"I don\'t have it" aborts with editOrder', (tester) async {
      final results = await _pump(tester);

      await tester.tap(find.byKey(const Key('ofdShortageEditOrder')));
      await tester.pumpAndSettle();

      expect(results.single.choice, OfdShortageChoice.editOrder);
      expect(results.single.approval, isNull);
      expect(find.text('Item short in this branch'), findsNothing);
    });

    testWidgets('a trip offers "don\'t send" instead of editing one order', (tester) async {
      final results = await _pump(tester, isTrip: true);

      expect(find.text("I don't have it, don't send"), findsOneWidget);
      await tester.tap(find.byKey(const Key('ofdShortageEditOrder')));
      await tester.pumpAndSettle();
      expect(results.single.choice, OfdShortageChoice.editOrder);
    });

    testWidgets('cancel returns cancelled', (tester) async {
      final results = await _pump(tester);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(results.single.choice, OfdShortageChoice.cancelled);
    });

    testWidgets('renders the Arabic copy', (tester) async {
      await _pump(tester, locale: const Locale('ar'));

      expect(find.text('البضاعة موجودة معي'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ofdShortageHaveIt')));
      await tester.pumpAndSettle();
      expect(find.text('وصلت ولم تُسجَّل'), findsOneWidget);
      expect(find.text('الرصيد في السيستم غلط'), findsOneWidget);
    });
  });

  group('ofdShortageInvoices', () {
    test('names the orders on the short lines, woo id first', () {
      final names = ofdShortageInvoices({
        'preview': {
          'approvable_shortages': [
            {'item_code': 'A', 'invoice': 'ACC-SINV-1'},
            {'item_code': 'B', 'invoice': 'ACC-SINV-2', 'woo_order_id': '18001'},
            {'item_code': 'C', 'invoices': ['ACC-SINV-1', 'ACC-SINV-3']},
          ],
        },
      });
      expect(names, ['ACC-SINV-1', '18001', 'ACC-SINV-3']);
    });

    test('reads the server shape: invoice_names on each shortage line', () {
      // services/delivery_handling.get_ofd_shortage_preview emits invoice_names.
      final names = ofdShortageInvoices({
        'preview': {
          'approvable_shortages': [
            {'item_code': 'A', 'invoice_names': ['ACC-SINV-7', 'ACC-SINV-8']},
            {'item_code': 'B', 'invoice_names': ['ACC-SINV-8']},
          ],
        },
      });
      expect(names, ['ACC-SINV-7', 'ACC-SINV-8']);
    });

    test('is empty when the preview does not say which order is short', () {
      expect(ofdShortageInvoices(_preview), isEmpty);
    });
  });
}
