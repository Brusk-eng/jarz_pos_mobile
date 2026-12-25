import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/constants/api_endpoints.dart';
import 'package:jarz_pos/src/core/constants/business_constants.dart';
import 'package:jarz_pos/src/core/network/dio_provider.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/replenishment/presentation/replenishment_matrix_screen.dart';

import '../../../helpers/mock_services.dart';

Map<String, dynamic> _item(
  String code,
  String name,
  num onHand,
  num send, {
  String size = 'Medium',
  bool negative = false,
}) => {
  'item_code': code,
  'item_name': name,
  'stock_uom': 'Nos',
  'jar_size': size.toLowerCase(),
  'on_hand': onHand,
  'stock_is_negative': negative,
  'sells_per_day': 3.0,
  'days_of_cover': 2.0,
  'target_days': 14,
  'suggested_qty': send,
  'available_at_source': 30,
  'send_now': send,
  'short_by': 0,
};

const _flavours = [
  'Lotus',
  'Mango',
  'Red Velvet',
  'Blueberry Cheesecake',
  'Pistachio',
  'Chocolate Fudge',
  'Tiramisu',
  'Strawberry',
];

/// [branchNames] branches x 8 items with a few realistic pool shapes: the
/// second item is oversubscribed so its Factory left is negative.
Map<String, dynamic> matrixPlan(List<String> branchNames) {
  final pool = <String, num>{};
  final branches = <Map<String, dynamic>>[];
  for (var b = 0; b < branchNames.length; b++) {
    final items = <Map<String, dynamic>>[];
    for (var i = 0; i < _flavours.length; i++) {
      final size = i == 7 ? 'Small' : (i.isEven ? 'Large' : 'Medium');
      final code = 'JAR-$i';
      final send = i == 5 ? 0 : (4 + i + b * 2);
      items.add(
        _item(
          code,
          '${_flavours[i]} ${size == 'Small' ? 'Small' : size}',
          2 + b,
          send,
          size: size,
        ),
      );
      pool[code] = i == 1 ? 6 : 40;
    }
    branches.add({
      'warehouse': 'WH$b - J',
      'branch': branchNames[b],
      'items': items,
      'summary': {
        'items_below_cover': 3,
        'total_send_now': 0,
        'negative_bins': 0,
      },
    });
  }
  return {
    'generated_on': '2026-12-21 08:00:00',
    'company': 'Jarz',
    'cover_days': 14,
    'sales_days': 30,
    'source': {'warehouse': 'Finished Goods - J', 'available': pool},
    'branches': branches,
    'summary': {'branches': branchNames.length},
  };
}

const matrixRoles = UserRoles(user: 'm@jarz', roles: [RoleNames.jarzManager]);

Future<void> pumpMatrix(
  WidgetTester tester, {
  required Size size,
  required List<String> branchNames,
  Locale locale = const Locale('en'),
  ThemeData? theme,
  Key? boundaryKey,
}) async {
  final dio = MockDio();
  dio.setResponse(
    ApiEndpoints.getBranchReplenishment,
    createSuccessResponse(data: matrixPlan(branchNames)),
  );
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(dio),
        userRolesFutureProvider.overrideWith((ref) async => matrixRoles),
      ],
      child: RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          theme: theme,
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ReplenishmentMatrixScreen(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
