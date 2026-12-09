import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/shift_monitor/data/shift_monitor_repository.dart';
import 'package:jarz_pos/src/features/shift_monitor/models/shift_monitor_models.dart';
import 'package:jarz_pos/src/features/shift_monitor/presentation/allow_close_shift_dialog.dart';

class _FakeShiftMonitorRepository extends ShiftMonitorRepository {
  _FakeShiftMonitorRepository(this.preview, {this.refusal}) : super(Dio());

  final ForceClosePreview preview;
  final Object? refusal;
  Map<String, dynamic>? submitted;

  @override
  Future<ForceClosePreview> fetchForceClosePreview(String openingEntry) async => preview;

  @override
  Future<AllowShiftCloseResult> allowShiftClose({
    required String openingEntry,
    required String reason,
  }) async {
    if (refusal != null) throw refusal!;
    submitted = {'opening_entry': openingEntry, 'reason': reason};
    return AllowShiftCloseResult(openingEntry: openingEntry, allowedCount: 2);
  }
}

ForceClosePreview _preview({bool blocked = true, bool alreadyAllowed = false}) =>
    ForceClosePreview.fromJson({
      'opening_entry': 'POS-OPN-7',
      'pos_profile': 'Dokki',
      'user': 'cashier@example.com',
      'user_full_name': 'Sara',
      'modes_of_payment': ['Cash'],
      'expected_amount': 0,
      'close_blockers': {
        'enabled': true,
        'blocked': blocked,
        'total': blocked ? 2 : 0,
        'categories': [
          if (blocked)
            {
              'key': 'negative_stock',
              'count': 1,
              'items': [
                {'ref': 'JAR-LOTUS', 'label': 'Lotus Jar', 'detail': '-3'},
              ],
            },
          if (blocked)
            {
              'key': 'payment_receipts',
              'count': 1,
              'items': [
                {'ref': 'PPR-1', 'label': 'Mona', 'detail': '350 InstaPay'},
              ],
            },
        ],
        if (alreadyAllowed)
          'allowed': {
            'count': 1,
            'items': [
              {'key': 'drawer_expenses', 'ref': 'EXP-1', 'label': 'Ice'},
            ],
            'by': 'belal@example.com',
            'by_name': 'Belal',
            'at': '2026-12-09T00:40:00',
            'reason': 'Approved by phone',
          },
      },
    });

/// Opens the dialog through [AllowCloseShiftDialog.show] and records what it
/// returned.
Future<(_FakeShiftMonitorRepository, List<String?>)> _pump(
  WidgetTester tester,
  ForceClosePreview preview, {
  Object? refusal,
}) async {
  final repository = _FakeShiftMonitorRepository(preview, refusal: refusal);
  final results = <String?>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [shiftMonitorRepositoryProvider.overrideWithValue(repository)],
      child: MaterialApp(
        locale: const Locale('en'),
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
                results.add(await AllowCloseShiftDialog.show(context, 'POS-OPN-7'));
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return (repository, results);
}

void main() {
  testWidgets('lists the open items, needs a reason and returns the opener',
      (tester) async {
    final (repository, results) = await _pump(tester, _preview());

    expect(find.text('Allow Sara to close'), findsOneWidget);
    expect(find.byKey(const Key('allowCloseItemsCard')), findsOneWidget);
    expect(find.text('2 open items will be allowed'), findsOneWidget);
    expect(find.text('Stock below zero (1)'), findsOneWidget);
    expect(find.text('Lotus Jar · -3'), findsOneWidget);
    expect(find.text('Payment receipts not confirmed (1)'), findsOneWidget);
    expect(find.byKey(const Key('allowCloseExisting')), findsNothing);

    // Under three characters is refused client-side.
    await tester.enterText(find.byKey(const Key('allowCloseReason')), 'ok');
    await tester.tap(find.byKey(const Key('allowCloseConfirm')));
    await tester.pumpAndSettle();
    expect(find.text('Write a reason of at least 3 characters.'), findsOneWidget);
    expect(repository.submitted, isNull);

    await tester.enterText(
      find.byKey(const Key('allowCloseReason')),
      '  Receipt confirmed by phone ',
    );
    await tester.tap(find.byKey(const Key('allowCloseConfirm')));
    await tester.pumpAndSettle();

    expect(repository.submitted, {
      'opening_entry': 'POS-OPN-7',
      'reason': 'Receipt confirmed by phone',
    });
    expect(find.byType(AllowCloseShiftDialog), findsNothing);
    expect(results, ['Sara']);
  });

  testWidgets('nothing blocking: says so and offers no confirm', (tester) async {
    final (repository, results) = await _pump(tester, _preview(blocked: false));

    expect(find.text('Nothing is blocking this shift'), findsOneWidget);
    expect(find.byKey(const Key('allowCloseConfirm')), findsNothing);
    expect(find.byKey(const Key('allowCloseReason')), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.submitted, isNull);
    expect(results, [null]);
  });

  testWidgets('an existing allowance is shown above the list', (tester) async {
    await _pump(tester, _preview(alreadyAllowed: true));

    expect(find.byKey(const Key('allowCloseExisting')), findsOneWidget);
    expect(find.textContaining('Allowed by Belal at'), findsOneWidget);
    expect(find.byKey(const Key('allowCloseConfirm')), findsOneWidget);
  });

  testWidgets('the server refusal is shown as sent', (tester) async {
    final (_, results) = await _pump(
      tester,
      _preview(),
      refusal: Exception('Nothing is blocking this shift'),
    );

    await tester.enterText(find.byKey(const Key('allowCloseReason')), 'Late receipt');
    await tester.tap(find.byKey(const Key('allowCloseConfirm')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('allowCloseError')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('allowCloseError'))).data,
      'Nothing is blocking this shift',
    );
    expect(find.byType(AllowCloseShiftDialog), findsOneWidget);
    expect(results, isEmpty);
  });
}
