import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/shift_monitor/data/shift_monitor_repository.dart';
import 'package:jarz_pos/src/features/shift_monitor/models/shift_monitor_models.dart';
import 'package:jarz_pos/src/features/shift_monitor/presentation/force_close_shift_dialog.dart';

class _FakeShiftMonitorRepository extends ShiftMonitorRepository {
  _FakeShiftMonitorRepository(this.preview) : super(Dio());

  final ForceClosePreview preview;
  Map<String, dynamic>? submitted;

  @override
  Future<ForceClosePreview> fetchForceClosePreview(String openingEntry) async => preview;

  @override
  Future<Map<String, dynamic>> forceCloseShift({
    required String openingEntry,
    required Map<String, double> closingAmounts,
    required String reason,
    bool acknowledgeUnsettled = false,
    bool acknowledgeCloseBlockers = false,
  }) async {
    submitted = {
      'opening_entry': openingEntry,
      'reason': reason,
      'acknowledge_unsettled': acknowledgeUnsettled,
      'acknowledge_close_blockers': acknowledgeCloseBlockers,
    };
    return {'closed': true};
  }
}

ForceClosePreview _preview({bool blocked = true}) => ForceClosePreview.fromJson({
      'opening_entry': 'POS-OPN-7',
      'pos_profile': 'Dokki',
      'user': 'cashier@example.com',
      'user_full_name': 'Sara',
      'modes_of_payment': ['Cash'],
      'expected_amount': 0,
      if (blocked)
        'close_blockers': {
          'enabled': true,
          'blocked': true,
          'total': 2,
          'categories': [
            {
              'key': 'negative_stock',
              'count': 1,
              'items': [
                {'ref': 'JAR-LOTUS', 'label': 'Lotus Jar', 'detail': '-3'},
              ],
            },
            {'key': 'stock_movements', 'count': 0, 'items': []},
            {
              'key': 'drawer_expenses',
              'count': 1,
              'items': [
                {'ref': 'EXP-1', 'label': 'Ice', 'detail': '80'},
              ],
            },
            {'key': 'payment_receipts', 'count': 0, 'items': []},
            {'key': 'online_payments', 'count': 0, 'items': []},
          ],
        },
    });

Future<_FakeShiftMonitorRepository> _pump(
  WidgetTester tester,
  ForceClosePreview preview,
) async {
  final repository = _FakeShiftMonitorRepository(preview);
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
        home: const Scaffold(body: ForceCloseShiftDialog(openingEntry: 'POS-OPN-7')),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return repository;
}

FilledButton _confirmButton(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(const Key('forceCloseConfirm')));

void main() {
  testWidgets('lists the open items and needs the responsibility box before closing',
      (tester) async {
    final repository = await _pump(tester, _preview());

    expect(find.byKey(const Key('forceCloseBlockersCard')), findsOneWidget);
    expect(find.text('Stock below zero (1)'), findsOneWidget);
    expect(find.text('Lotus Jar · -3'), findsOneWidget);
    expect(find.text('Drawer expenses awaiting approval (1)'), findsOneWidget);
    expect(_confirmButton(tester).onPressed, isNull);

    await tester.enterText(find.byType(TextFormField).at(0), '1200');
    await tester.enterText(find.byType(TextFormField).at(1), 'Cashier left early');
    await tester.ensureVisible(find.byKey(const Key('forceCloseBlockersAck')));
    await tester.tap(find.byKey(const Key('forceCloseBlockersAck')));
    await tester.pumpAndSettle();
    expect(_confirmButton(tester).onPressed, isNotNull);

    await tester.tap(find.byKey(const Key('forceCloseConfirm')));
    await tester.pumpAndSettle();

    expect(repository.submitted?['acknowledge_close_blockers'], isTrue);
    expect(repository.submitted?['reason'], 'Cashier left early');
  });

  testWidgets('the reason stays required even with the box ticked', (tester) async {
    final repository = await _pump(tester, _preview());

    await tester.enterText(find.byType(TextFormField).at(0), '1200');
    await tester.ensureVisible(find.byKey(const Key('forceCloseBlockersAck')));
    await tester.tap(find.byKey(const Key('forceCloseBlockersAck')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('forceCloseConfirm')));
    await tester.pumpAndSettle();

    expect(repository.submitted, isNull);
  });

  testWidgets('no open items: no box, and no acknowledgement is sent', (tester) async {
    final repository = await _pump(tester, _preview(blocked: false));

    expect(find.byKey(const Key('forceCloseBlockersCard')), findsNothing);
    await tester.enterText(find.byType(TextFormField).at(0), '900');
    await tester.enterText(find.byType(TextFormField).at(1), 'Closing for absent cashier');
    await tester.tap(find.byKey(const Key('forceCloseConfirm')));
    await tester.pumpAndSettle();

    expect(repository.submitted?['acknowledge_close_blockers'], isFalse);
  });
}
