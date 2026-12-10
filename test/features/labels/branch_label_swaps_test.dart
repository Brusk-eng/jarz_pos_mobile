import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/constants/api_endpoints.dart';
import 'package:jarz_pos/src/features/labels/data/labels_repository.dart';
import 'package:jarz_pos/src/features/labels/models/label_models.dart';
import 'package:jarz_pos/src/features/labels/presentation/screens/branch_label_swaps_screen.dart';

import '../../helpers/mock_services.dart';

Map<String, dynamic> _payload() => {
      'can_record': 1,
      'branches': ['Nasr city - J'],
      'customers': [
        {
          'customer': 'CUST-1',
          'customer_name': 'Cafe One',
          'labels': [
            {
              'name': 'LBL-1',
              'item': 'JAR-MANGO',
              'item_name': 'Mango',
              'size': 'Medium',
              'storage_location': 'Nasr city - J',
              'swapped_qty_month': 3,
            },
            {
              'name': 'LBL-2',
              'item': 'JAR-LOTUS',
              'item_name': 'Lotus',
              'size': 'Small',
              'storage_location': 'Nasr city - J',
              'swapped_qty_month': 0,
            },
          ],
        },
        {
          'customer': 'CUST-2',
          'customer_name': 'Cafe Two',
          'labels': [
            {'name': 'LBL-3', 'item_name': 'Tiramisu', 'size': 'Large'},
          ],
        },
      ],
    };

Future<void> _pumpScreen(
  WidgetTester tester,
  Future<BranchSwapLabels> Function() load,
) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      branchSwapLabelsProvider.overrideWith((ref) => load()),
    ],
    child: MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: const BranchLabelSwapsScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  group('BranchSwapLabels.fromJson', () {
    test('parses customers, labels and branches', () {
      final data = BranchSwapLabels.fromJson(_payload());

      expect(data.canRecord, isTrue);
      expect(data.branches, ['Nasr city - J']);
      expect(data.customers.map((c) => c.customerName),
          ['Cafe One', 'Cafe Two']);
      final mango = data.customers.first.labels.first;
      expect(mango.name, 'LBL-1');
      expect(mango.item, 'JAR-MANGO');
      expect(mango.itemName, 'Mango');
      expect(mango.size, 'Medium');
      expect(mango.storageLocation, 'Nasr city - J');
      expect(mango.swappedQtyMonth, 3);
    });

    test('missing keys read as empty, never throw', () {
      final empty = BranchSwapLabels.fromJson(const {});
      expect(empty.canRecord, isFalse);
      expect(empty.branches, isEmpty);
      expect(empty.customers, isEmpty);

      final sparse = BranchSwapLabels.fromJson({
        'customers': [
          {
            'customer': 'CUST-9',
            'labels': [
              {'name': 'LBL-9', 'item': 'JAR-X'},
              {'name': 'LBL-10'},
            ],
          },
          // A customer with no labels is dropped.
          {'customer': 'CUST-0'},
        ],
      });
      final customer = sparse.customers.single;
      expect(customer.customerName, 'CUST-9');
      expect(customer.labels.first.itemName, 'JAR-X');
      expect(customer.labels.last.itemName, 'LBL-10');
      expect(customer.labels.last.size, isNull);
      expect(customer.labels.last.swappedQtyMonth, 0);
    });
  });

  test('repository calls get_branch_swap_labels', () async {
    final dio = MockDio();
    dio.setResponse(ApiEndpoints.getBranchSwapLabels, {'message': _payload()});

    final data = await LabelsRepository(dio).getBranchSwapLabels();

    expect(
      dio.requestLog.any((r) => r['path'] == ApiEndpoints.getBranchSwapLabels),
      isTrue,
    );
    expect(data.customers, hasLength(2));
  });

  group('BranchLabelSwapsScreen', () {
    testWidgets('rows grouped by customer, with the swap button',
        (tester) async {
      await _pumpScreen(
          tester, () async => BranchSwapLabels.fromJson(_payload()));

      expect(find.text('Label swaps'), findsOneWidget);
      expect(find.text('Cafe One'), findsOneWidget);
      expect(find.text('Cafe Two'), findsOneWidget);
      expect(find.text('Mango'), findsOneWidget);
      expect(find.text('Lotus'), findsOneWidget);
      expect(find.text('Tiramisu'), findsOneWidget);
      expect(find.text('Medium · 3 swapped this month'), findsOneWidget);
      // Nothing swapped this month: the size alone.
      expect(find.text('Small'), findsOneWidget);
      expect(find.text('Label swapped'), findsNWidgets(3));

      // The existing sheet opens with the flavour name.
      await tester.tap(find.byKey(const ValueKey('label-swap-LBL-1')));
      await tester.pumpAndSettle();
      expect(find.text('Label swapped · Mango'), findsOneWidget);
    });

    testWidgets('empty branch shows the empty message', (tester) async {
      await _pumpScreen(
          tester, () async => BranchSwapLabels.fromJson(const {}));

      expect(find.text('No customer labels are kept at your branch.'),
          findsOneWidget);
    });

    testWidgets('"Not permitted" shows a plain message', (tester) async {
      await _pumpScreen(
        tester,
        () async => throw createMockDioException(
          message: 'Not permitted',
          statusCode: 403,
          data: {'exc_type': 'PermissionError', 'message': 'Not permitted'},
          type: DioExceptionType.badResponse,
        ),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('Mango'), findsNothing);
      expect(
        find.text(lookupAppLocalizations(const Locale('en')).userErrorForbidden),
        findsOneWidget,
      );
    });
  });
}
