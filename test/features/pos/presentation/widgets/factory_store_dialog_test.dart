// The "Factory store" setting (factory-fulfilment): managers pick the store
// B2B Supply orders ship from, in the app, with no trip to Frappe Desk.
library;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/pos/data/models/draft_cart.dart';
import 'package:jarz_pos/src/features/pos/data/models/factory_fulfilment_config.dart';
import 'package:jarz_pos/src/features/pos/data/repositories/draft_cart_repository.dart';
import 'package:jarz_pos/src/features/pos/data/repositories/pos_repository.dart';
import 'package:jarz_pos/src/features/pos/presentation/widgets/factory_store_dialog.dart';
import 'package:jarz_pos/src/features/pos/state/factory_fulfilment_providers.dart';
import 'package:jarz_pos/src/features/pos/state/pos_notifier.dart';

import '../../../../helpers/mock_services.dart';

const _options = [
  FactoryWarehouseOption(
    name: 'Finished Goods - J',
    warehouseName: 'Finished Goods',
  ),
  FactoryWarehouseOption(name: 'Factory FG 2 - J', warehouseName: 'Factory FG 2'),
];

FactoryFulfilmentConfig _config({
  String? warehouse = 'Finished Goods - J',
  bool canConfigure = true,
}) => FactoryFulfilmentConfig(
  enabled: warehouse != null,
  warehouse: warehouse,
  allowed: true,
  canConfigure: canConfigure,
  warehouseOptions: _options,
);

class _MemoryDraftRepository extends DraftCartRepository {
  @override
  Future<List<DraftCart>> loadAll() async => const [];
}

class _FakeRepository extends PosRepository {
  _FakeRepository() : super(Dio());

  FactoryFulfilmentConfig config = _config();
  Object? setError;
  final setCalls = <String>[];

  @override
  Future<FactoryFulfilmentConfig> getFactoryFulfilmentConfig() async => config;

  @override
  Future<FactoryFulfilmentConfig> setFactoryFulfilmentWarehouse(
    String warehouse,
  ) async {
    setCalls.add(warehouse);
    final error = setError;
    if (error != null) throw error;
    config = _config(warehouse: warehouse);
    return config;
  }
}

Future<void> _pumpLauncher(WidgetTester tester, _FakeRepository repo) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        posRepositoryProvider.overrideWithValue(repo),
        posNotifierProvider.overrideWith(
          (ref) => PosNotifier(repo, _MemoryDraftRepository()),
        ),
      ],
      child: MaterialApp(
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
              onPressed: () => showFactoryStoreDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the current store and changes it after a confirm', (
    tester,
  ) async {
    final repo = _FakeRepository();
    await _pumpLauncher(tester, repo);

    expect(find.text('Current store: Finished Goods'), findsOneWidget);
    expect(find.text('Factory FG 2'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('factory-store-option-Factory FG 2 - J')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('factory-store-save')));
    await tester.pumpAndSettle();

    // Nothing is sent before the confirm.
    expect(repo.setCalls, isEmpty);
    expect(find.text('Use Factory FG 2 as the factory store?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('factory-store-confirm')));
    await tester.pumpAndSettle();

    expect(repo.setCalls, ['Factory FG 2 - J']);
    expect(find.byType(FactoryStoreDialog), findsNothing);
    expect(find.text('Factory store set to Factory FG 2'), findsOneWidget);
  });

  testWidgets('shows the server refusal and stays open', (tester) async {
    final repo = _FakeRepository()
      ..setError = Exception(
        '2 undispatched factory orders still use the old store',
      );
    await _pumpLauncher(tester, repo);

    await tester.tap(
      find.byKey(const ValueKey('factory-store-option-Factory FG 2 - J')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('factory-store-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('factory-store-confirm')));
    await tester.pumpAndSettle();

    expect(find.byType(FactoryStoreDialog), findsOneWidget);
    expect(
      find.text('2 undispatched factory orders still use the old store'),
      findsOneWidget,
    );
  });

  testWidgets('a store not set yet reads as not set', (tester) async {
    final repo = _FakeRepository()..config = _config(warehouse: null);
    await _pumpLauncher(tester, repo);

    expect(find.text('Current store: Not set'), findsOneWidget);
    // Save stays off until a store is picked.
    final save = tester.widget<FilledButton>(
      find.byKey(const ValueKey('factory-store-save')),
    );
    expect(save.onPressed, isNull);
  });

  test('the side menu entry follows can_configure', () async {
    for (final canConfigure in [true, false]) {
      final repo = _FakeRepository()
        ..config = _config(canConfigure: canConfigure);
      final container = ProviderContainer(
        overrides: [posRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);
      expect(container.read(factoryStoreMenuVisibleProvider), isFalse);
      await container.read(factoryFulfilmentConfigProvider.future);
      expect(container.read(factoryStoreMenuVisibleProvider), canConfigure);
    }
  });

  group('wire format', () {
    test('config parses can_configure and warehouse_options', () {
      final config = FactoryFulfilmentConfig.fromJson({
        'enabled': 1,
        'warehouse': 'Finished Goods - J',
        'allowed': true,
        'can_configure': true,
        'warehouse_options': [
          {'name': 'Finished Goods - J', 'warehouse_name': 'Finished Goods'},
          {'name': '', 'warehouse_name': 'Broken'},
        ],
      });
      expect(config.canConfigure, isTrue);
      expect(config.warehouseOptions.single.label, 'Finished Goods');
      expect(config.warehouseLabel, 'Finished Goods');
    });

    test('the setter posts the warehouse and surfaces a refusal', () async {
      final dio = MockDio();
      dio.setResponse(
        '/api/method/jarz_pos.api.factory_fulfilment.set_factory_fulfilment_warehouse',
        createSuccessResponse(
          data: {
            'enabled': true,
            'warehouse': 'Factory FG 2 - J',
            'allowed': true,
            'can_configure': true,
            'warehouse_options': const [],
          },
        ),
      );
      final config = await PosRepository(
        dio,
      ).setFactoryFulfilmentWarehouse('Factory FG 2 - J');
      expect(dio.requestLog.single['data'], {'warehouse': 'Factory FG 2 - J'});
      expect(config.warehouse, 'Factory FG 2 - J');

      final refusing = MockDio()
        ..setError(
          '/api/method/jarz_pos.api.factory_fulfilment.set_factory_fulfilment_warehouse',
          createMockDioException(
            message: '2 undispatched factory orders still use the old store',
            statusCode: 417,
          ),
        );
      await expectLater(
        PosRepository(refusing).setFactoryFulfilmentWarehouse('X'),
        throwsA(isA<Exception>()),
      );
    });
  });
}
