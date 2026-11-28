// Partner settlement: the unsettled trips are grouped by day into collapsible
// sections, each showing the day's total, so the operator can check the list
// against the partner's invoice one day at a time. A day-level checkbox ticks
// or clears every trip of that day.

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/partner_settlements/data/partner_settlements_service.dart';
import 'package:jarz_pos/src/features/partner_settlements/presentation/widgets/delivery_partner_settle_screen.dart';

class _FakeService extends PartnerSettlementsService {
  _FakeService(this.trips) : super(Dio());

  final List<Map<String, dynamic>> trips;

  @override
  Future<List<Map<String, dynamic>>> getDeliveryPartnerUnsettledDetails(
    String deliveryPartner,
  ) async => trips;

  List<String>? settled;

  @override
  Future<Map<String, dynamic>> settleDeliveryPartner({
    required String deliveryPartner,
    String? bankAccount,
    required List<String> courierTransactions,
    List<Map<String, dynamic>> extraCharges = const [],
  }) async {
    settled = List.of(courierTransactions);
    return {'journal_entry': 'ACC-JV-0001'};
  }
}

Map<String, dynamic> _weeklyFee(String name, String date, double fee) => {
  'name': name,
  'row_type': 'recurring_fee',
  'invoice': 'Weekly fee $date',
  'date': date,
  'fee': fee,
};

Map<String, dynamic> _trip(String name, String date, double fee) => {
  'name': name,
  'invoice': 'INV-$name',
  'date': date,
  'fee': fee,
};

Future<void> _pump(
  WidgetTester tester,
  List<Map<String, dynamic>> trips, {
  _FakeService? service,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        partnerSettlementsServiceProvider.overrideWithValue(
          service ?? _FakeService(trips),
        ),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: DeliveryPartnerSettleScreen(
          deliveryPartner: 'DP-1',
          displayName: 'Partner',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final trips = [
    // Out of order on purpose: recurring fees are appended after the trips.
    _trip('T3', '2026-11-21 18:00:00', 30),
    _trip('T1', '2026-11-20 10:15:00', 50),
    _trip('T2', '2026-11-20 14:30:00', 25),
  ];

  testWidgets('groups trips by day, oldest first, with day totals, collapsed', (
    tester,
  ) async {
    await _pump(tester, trips);

    final days = find.byType(ExpansionTile);
    expect(days, findsNWidgets(2));
    expect(find.text('Fri, Nov 20, 2026'), findsOneWidget);
    expect(find.text('Sat, Nov 21, 2026'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Fri, Nov 20, 2026')).dy,
      lessThan(tester.getTopLeft(find.text('Sat, Nov 21, 2026')).dy),
    );
    // Day totals sit in the header.
    expect(find.textContaining('75.00'), findsOneWidget);
    expect(find.textContaining('30.00'), findsOneWidget);
    // Several days → collapsed: the trips are not shown yet.
    expect(find.text('INV-T1'), findsNothing);
    expect(find.textContaining('INV-T1'), findsNothing);

    await tester.tap(find.text('Fri, Nov 20, 2026'));
    await tester.pumpAndSettle();
    expect(find.textContaining('INV-T1'), findsOneWidget);
    expect(find.textContaining('INV-T2'), findsOneWidget);
    expect(find.textContaining('INV-T3'), findsNothing);
  });

  testWidgets('day checkbox ticks the whole day and feeds the totals', (
    tester,
  ) async {
    await _pump(tester, trips);

    expect(find.text('0 of 3 selected'), findsOneWidget);
    // Leading checkbox of the first (Nov 20) day.
    final dayCheckbox = find.descendant(
      of: find.byType(ExpansionTile).first,
      matching: find.byType(Checkbox),
    );
    await tester.tap(dayCheckbox.first);
    await tester.pumpAndSettle();
    expect(find.text('2 of 3 selected'), findsOneWidget);
    expect(find.textContaining('2 of 2 selected'), findsOneWidget);

    // Tapping a fully ticked day clears it.
    await tester.tap(dayCheckbox.first);
    await tester.pumpAndSettle();
    expect(find.text('0 of 3 selected'), findsOneWidget);
  });

  testWidgets('a single day opens expanded', (tester) async {
    await _pump(tester, trips.sublist(1));
    expect(find.byType(ExpansionTile), findsOneWidget);
    expect(find.textContaining('INV-T1'), findsOneWidget);
  });

  testWidgets(
    'a weekly fee dated on a trip day stays out of that day: not in its '
    'total, not ticked by its checkbox; settle sends exactly the day trips',
    (tester) async {
      final rows = [...trips, _weeklyFee('RF-1', '2026-11-20', 500)];
      final service = _FakeService(rows);
      await _pump(tester, rows, service: service);

      // Still two day groups; Nov 20 totals the two trips only (75, not 575).
      expect(find.byType(ExpansionTile), findsNWidgets(2));
      expect(find.textContaining('575.00'), findsNothing);
      expect(find.textContaining('75.00'), findsOneWidget);
      // The fee is its own row, visible without opening any day.
      expect(find.text('Weekly fee 2026-11-20'), findsOneWidget);

      // Tick the Nov 20 day: its two trips, not the fee.
      await tester.tap(
        find
            .descendant(
              of: find.byType(ExpansionTile).first,
              matching: find.byType(Checkbox),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('2 of 4 selected'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, 'Settle'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
      await tester.pumpAndSettle();

      expect(service.settled, unorderedEquals(['T1', 'T2']));
    },
  );
}
