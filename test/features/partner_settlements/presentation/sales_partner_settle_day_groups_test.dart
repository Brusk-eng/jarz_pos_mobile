// Sales partner settlement review: the unsettled orders are grouped by day
// into collapsible sections with each day's commission total and online/cash
// split. Settling still settles every unsettled order (one backend JE).

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/partner_settlements/data/partner_settlements_service.dart';
import 'package:jarz_pos/src/features/partner_settlements/presentation/widgets/sales_partner_settle_screen.dart';

class _FakeService extends PartnerSettlementsService {
  _FakeService(this.orders) : super(Dio());

  final List<Map<String, dynamic>> orders;
  String? requestedPartner;
  String? settledPartner;

  @override
  Future<List<Map<String, dynamic>>> getSalesPartnerUnsettledDetails(
    String salesPartner,
  ) async {
    requestedPartner = salesPartner;
    return orders;
  }

  @override
  Future<Map<String, dynamic>> settleSalesPartner({
    required String salesPartner,
    String? posProfile,
  }) async {
    settledPartner = salesPartner;
    return {'journal_entry': 'ACC-JV-0002'};
  }
}

Map<String, dynamic> _order(
  String name,
  String date,
  double base,
  double vat,
  String mode,
) => {
  'name': name,
  'invoice': 'SINV-$name',
  'customer_name': 'Customer $name',
  'date': date,
  'payment_mode': mode,
  'base': base,
  'vat': vat,
  'fee': base + vat,
};

Future<_FakeService> _pump(
  WidgetTester tester,
  List<Map<String, dynamic>> orders,
) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final service = _FakeService(orders);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [partnerSettlementsServiceProvider.overrideWithValue(service)],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: SalesPartnerSettleScreen(salesPartner: 'Talabat'),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return service;
}

void main() {
  final orders = [
    _order('B', '2026-11-21 19:00:00', 50, 7, 'Cash'),
    _order('A1', '2026-11-20 12:00:00', 100, 14, 'Online'),
    _order('A2', '2026-11-20 15:30:00', 20, 2.8, 'Cash'),
  ];

  testWidgets('groups orders by day, oldest first, with day totals', (
    tester,
  ) async {
    final service = await _pump(tester, orders);
    expect(service.requestedPartner, 'Talabat');

    expect(find.byType(ExpansionTile), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('Fri, Nov 20, 2026')).dy,
      lessThan(tester.getTopLeft(find.text('Sat, Nov 21, 2026')).dy),
    );
    // Nov 20 fee total 136.80 = 114 online + 22.80 cash.
    expect(find.textContaining('136.80'), findsOneWidget);
    expect(find.textContaining('22.80'), findsOneWidget);
    // Collapsed: no order rows until a day is opened.
    expect(find.textContaining('SINV-A1'), findsNothing);

    await tester.tap(find.text('Fri, Nov 20, 2026'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SINV-A1'), findsOneWidget);
    expect(find.textContaining('SINV-A2'), findsOneWidget);
    expect(find.textContaining('Customer A1'), findsOneWidget);
    expect(find.textContaining('SINV-B'), findsNothing);
  });

  testWidgets('settle confirms the whole set and calls the batch settle', (
    tester,
  ) async {
    final service = await _pump(tester, orders);

    // Grand total across all days: 114 + 22.80 + 57 = 193.80.
    expect(find.textContaining('193.80'), findsOneWidget);

    await tester.tap(find.widgetWithText(ElevatedButton, 'Settle commission'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm commission settlement'), findsOneWidget);
    expect(service.settledPartner, isNull);

    await tester.tap(find.widgetWithText(FilledButton, 'Confirm'));
    await tester.pumpAndSettle();
    expect(service.settledPartner, 'Talabat');
  });

  testWidgets('a single day opens expanded', (tester) async {
    await _pump(tester, orders.sublist(1));
    expect(find.byType(ExpansionTile), findsOneWidget);
    expect(find.textContaining('SINV-A1'), findsOneWidget);
  });
}
