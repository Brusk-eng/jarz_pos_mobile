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

Map<String, dynamic> _holds({bool keepBlueberry = true}) => {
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
          'keep': keepBlueberry,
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
    createSuccessResponse(data: _holds(keepBlueberry: false)),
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
  testWidgets('a flavour is sent to the branches and the plan reloads', (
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
      createSuccessResponse(data: _holds(keepBlueberry: false)),
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('hold-ACC-SINV-1-Blueberry Large')),
        matching: find.text('To branches'),
      ),
    );
    await tester.pumpAndSettle();

    final post = dio.requestLog.singleWhere(
      (r) => r['path'] == setFactoryOrderHoldPath,
    );
    expect(post['data'], {
      'invoice': 'ACC-SINV-1',
      'item_code': 'Blueberry Large',
      'keep': 0,
    });
    expect(
      dio.requestLog.where(
        (r) => r['path'] == ApiEndpoints.getBranchReplenishment,
      ),
      isNotEmpty,
    );
    expect(
      find.text('4 jars kept · 14 open to the branches'),
      findsOneWidget,
    );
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
    expect(find.text('للفروع'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
