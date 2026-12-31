import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/constants/api_endpoints.dart';
import 'package:jarz_pos/src/core/network/dio_provider.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/replenishment/data/factory_order_holds.dart';
import 'package:jarz_pos/src/features/replenishment/presentation/replenishment_matrix_screen.dart';

import '../../../helpers/mock_services.dart';
import 'replenishment_matrix_fixture.dart';

Map<String, dynamic> _holds({double keepBlueberry = 14}) => {
  'orders': [
    {
      'invoice': 'ACC-SINV-1',
      'order_ref': '24910',
      'customer': 'MOJ',
      'delivery_date': '2026-12-30',
      'lines': [
        {
          'item_code': 'Blueberry Large',
          'item_name': 'Blueberry Large',
          'qty': 14,
          'at_factory': 18,
          'keep_qty': keepBlueberry,
          'keep': keepBlueberry >= 14,
        },
        {
          'item_code': 'Molten Large',
          'item_name': 'Molten Large',
          'qty': 4,
          'at_factory': 4,
          'keep': true,
        },
      ],
    },
  ],
};

Future<MockDio> _pump(
  WidgetTester tester, {
  Map<String, dynamic>? holds,
  Locale locale = const Locale('en'),
}) async {
  final dio = MockDio();
  dio.setResponse(
    ApiEndpoints.getBranchReplenishment,
    createSuccessResponse(data: matrixPlan(['Dokki', 'Nasr City', '6 Oct'])),
  );
  if (holds == null) {
    dio.setError(getFactoryOrderHoldsPath, createMockDioException());
  } else {
    dio.setResponse(
      getFactoryOrderHoldsPath,
      createSuccessResponse(data: holds),
    );
  }
  dio.setResponse(
    setFactoryOrderHoldPath,
    createSuccessResponse(data: _holds(keepBlueberry: 9)),
  );
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        userRolesFutureProvider.overrideWith((ref) async => matrixRoles),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ReplenishmentMatrixScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return dio;
}

void main() {
  testWidgets('part of a flavour goes to the branches and the plan reloads', (
    tester,
  ) async {
    final dio = await _pump(tester, holds: _holds());
    expect(find.text('18 jars kept'), findsOneWidget);
    await tester.tap(find.text('Factory orders: MOJ'));
    await tester.pumpAndSettle();
    expect(find.text('Needs 14 · factory has 18'), findsOneWidget);

    dio.clearLog();
    dio.setResponse(
      getFactoryOrderHoldsPath,
      createSuccessResponse(data: _holds(keepBlueberry: 9)),
    );
    final row = find.byKey(const ValueKey('hold-ACC-SINV-1-Blueberry Large'));
    Finder inRow(Finder f) => find.descendant(of: row, matching: f);
    expect(inRow(find.text('To branches 4')), findsOneWidget);
    // More than the order needs goes back to what it needs.
    await tester.enterText(inRow(find.byType(TextField)), '40');
    await tester.pump();
    expect(inRow(find.text('14')), findsOneWidget);
    await tester.enterText(inRow(find.byType(TextField)), '١٠');
    await tester.pump();
    expect(inRow(find.text('To branches 8')), findsOneWidget);
    await tester.tap(inRow(find.byIcon(Icons.remove_circle_outline)));
    await tester.pump();
    expect(inRow(find.text('9')), findsOneWidget);
    expect(inRow(find.text('To branches 9')), findsOneWidget);
    expect(dio.requestLog, isEmpty);
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final post = dio.requestLog.singleWhere(
      (r) => r['path'] == setFactoryOrderHoldPath,
    );
    expect(post['data'], {
      'invoice': 'ACC-SINV-1',
      'item_code': 'Blueberry Large',
      'keep': 0,
      'keep_qty': 9.0,
    });
    expect(
      dio.requestLog.where(
        (r) => r['path'] == ApiEndpoints.getBranchReplenishment,
      ),
      isNotEmpty,
    );
    expect(find.text('13 jars kept · 5 open to the branches'), findsOneWidget);
  });

  test('orders share the jars standing in the factory, first one first', () {
    FactoryHoldOrder order(String name, double qty, double keep) =>
        FactoryHoldOrder(
          invoice: name,
          orderRef: name,
          customer: name,
          deliveryDate: null,
          lines: [
            FactoryHoldLine(
              itemCode: 'A',
              itemName: 'A',
              qty: qty,
              atFactory: 12,
              keepQty: keep,
            ),
          ],
        );
    final orders = [order('1', 10, 10), order('2', 10, 10)];
    var s = splitFactoryHolds(orders);
    expect((s['1|A']!.kept, s['2|A']!.kept), (10, 2));
    expect(s['2|A']!.toBranches, 0);
    // The second order takes what the first gives up, until it is lowered too.
    s = splitFactoryHolds(orders, {'1|A': 4});
    expect((s['2|A']!.kept, s['2|A']!.toBranches), (8, 0));
    s = splitFactoryHolds(orders, {'1|A': 4, '2|A': 3});
    expect((s['1|A']!.toBranches, s['2|A']!.toBranches), (5, 5));
  });

  testWidgets('hidden when the server has no answer or no orders', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.textContaining('Factory orders'), findsNothing);
    expect(find.text('Factory left'), findsOneWidget);
  });

  testWidgets('Arabic fits a small phone', (tester) async {
    await _pump(tester, holds: _holds(), locale: const Locale('ar'));
    await tester.tap(find.text('طلبات من المصنع: MOJ'));
    await tester.pumpAndSettle();
    expect(find.textContaining('للفروع '), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
