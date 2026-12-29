// "Ship from factory" on a B2B Supply order (topic: factory-fulfilment).
//
// The order stays booked under its branch POS profile; only its stock comes
// from the factory finished-goods store. These tests pin down when the switch
// is offered, that it resets when the purpose leaves B2B Supply, that it
// re-reads the catalog with `from_factory=1`, that checkout and amendments send
// `fulfil_from_factory`, and that drafts keep it.
library;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/pos/data/models/draft_cart.dart';
import 'package:jarz_pos/src/features/pos/data/models/factory_fulfilment_config.dart';
import 'package:jarz_pos/src/features/pos/data/models/pos_models.dart';
import 'package:jarz_pos/src/features/pos/data/repositories/draft_cart_repository.dart';
import 'package:jarz_pos/src/features/pos/data/repositories/pos_repository.dart';
import 'package:jarz_pos/src/features/pos/presentation/widgets/ship_from_factory_switch.dart';
import 'package:jarz_pos/src/features/pos/state/pos_notifier.dart';

import '../../../helpers/mock_services.dart';

const _b2bSupply = CommercialPolicy(
  name: 'POL-B2B',
  policyName: 'B2B Supply',
  orderPurpose: 'B2B Supply',
);

const _sample = CommercialPolicy(
  name: 'POL-SAMPLE',
  policyName: 'Sample',
  orderPurpose: 'Sample',
);

const _factoryOn = FactoryFulfilmentConfig(
  enabled: true,
  warehouse: 'Finished Goods - J',
  allowed: true,
);

class _MemoryDraftRepository extends DraftCartRepository {
  final List<DraftCart> saved = [];

  @override
  Future<void> upsert(DraftCart draft) async {
    saved.removeWhere((d) => d.id == draft.id);
    saved.add(draft);
  }

  @override
  Future<List<DraftCart>> loadAll() async => List.of(saved);

  @override
  Future<void> delete(String id) async => saved.removeWhere((d) => d.id == id);
}

/// B2B-capable fake: records the `fromFactory` flag of every catalog read and
/// the `fulfilFromFactory` flag of every invoice call.
class _FactoryPosRepository extends PosRepository {
  _FactoryPosRepository() : super(Dio());

  FactoryFulfilmentConfig config = _factoryOn;
  final itemsFromFactory = <bool>[];
  final bundlesFromFactory = <bool>[];
  final createFulfil = <bool>[];
  final amendFulfil = <bool?>[];

  @override
  Future<FactoryFulfilmentConfig> getFactoryFulfilmentConfig() async => config;

  @override
  Future<List<Map<String, dynamic>>> getPosProfiles() async => const [
    {'name': 'Nasr city'},
  ];

  @override
  Future<B2bPricingContext> getB2bPricingContext({
    required String profile,
    required String customer,
    required String orderPurpose,
  }) async {
    return B2bPricingContext(
      profile: profile,
      customer: customer,
      orderPurpose: orderPurpose,
      commercialPolicy: CommercialPolicy(
        name: orderPurpose == 'B2B Supply' ? 'POL-B2B' : 'POL-SC',
        policyName: orderPurpose,
        orderPurpose: orderPurpose,
      ),
      priceList: {
        'name': '$orderPurpose Price',
        'display_label': '$orderPurpose Price',
        'currency': 'EGP',
        'is_default': true,
        'zero_shipping_default': false,
      },
    );
  }

  @override
  Future<List<Map<String, dynamic>>> getItems(
    String posProfile, {
    String? priceList,
    String? customer,
    String? orderPurpose,
    bool fromFactory = false,
  }) async {
    itemsFromFactory.add(fromFactory);
    return [
      {
        'name': 'JAR',
        'item_name': 'Jar',
        'rate': 50.0,
        'price_list_rate': 50.0,
        'actual_qty': fromFactory ? 400.0 : 3.0,
      },
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> getBundles(
    String posProfile, {
    String? priceList,
    String? customer,
    String? orderPurpose,
    bool fromFactory = false,
  }) async {
    bundlesFromFactory.add(fromFactory);
    return const [];
  }

  @override
  Future<List<Map<String, dynamic>>> getPosPriceLists(String posProfile) async =>
      const [];

  @override
  Future<List<CommercialPolicy>> getCommercialPolicies(
    String posProfile,
  ) async => const [_b2bSupply, _sample];

  @override
  Future<Map<String, dynamic>> createInvoice({
    required String posProfile,
    required List<Map<String, dynamic>> items,
    Map<String, dynamic>? customer,
    String? requiredDeliveryDatetime,
    String? deliveryEndDatetime,
    bool deliverySlotExplicit = false,
    String? salesPartner,
    String? paymentType,
    bool isPickup = false,
    String? paymentMethod,
    String? priceList,
    bool zeroShippingOverride = false,
    bool posProfileOverride = false,
    double? customDeliveryIncome,
    String? orderPurpose,
    String? commercialPolicy,
    String? policyReason,
    String? employeePayment,
    List<String> promoCodes = const [],
    bool fulfilFromFactory = false,
  }) async {
    createFulfil.add(fulfilFromFactory);
    return {'name': 'INV-1'};
  }

  @override
  Future<Map<String, dynamic>> submitInvoiceAmendment({
    required String sourceInvoiceId,
    required String posProfile,
    required List<Map<String, dynamic>> items,
    Map<String, dynamic>? customer,
    String? requiredDeliveryDatetime,
    String? deliveryEndDatetime,
    bool deliverySlotExplicit = false,
    String? salesPartner,
    String? paymentType,
    bool isPickup = false,
    String? paymentMethod,
    String? priceList,
    bool zeroShippingOverride = false,
    String? idempotencyKey,
    bool posProfileOverride = false,
    double? expectedSourceGrandTotal,
    int? expectedSourceItemCount,
    double? customDeliveryIncome,
    String? orderPurpose,
    String? commercialPolicy,
    String? policyReason,
    String? employeePayment,
    List<String>? promoCodes,
    bool keepSourcePromoCodes = false,
    bool? fulfilFromFactory,
    bool confirmLargeReduction = false,
  }) async {
    amendFulfil.add(fulfilFromFactory);
    return {'success': true, 'name': 'INV-1-1'};
  }
}

Map<String, dynamic> _branchCustomer() => const {
  'name': 'CUST-B2B',
  'customer_name': 'Cafe Branch',
  'selected_shipping_address_name': 'CUST-B2B-Nasr',
  'selected_shipping_address_territory': 'Nasr City',
  'selected_shipping_address_territory_pos_profile': 'Nasr city',
};

Future<void> _flush() => Future<void>.delayed(Duration.zero);

/// A B2B-mode B2B Supply order, ready for checkout, with the factory config
/// already loaded.
Future<(PosNotifier, _FactoryPosRepository, _MemoryDraftRepository)>
_b2bSupplyOrder({String purpose = 'B2B Supply'}) async {
  final repository = _FactoryPosRepository();
  final drafts = _MemoryDraftRepository();
  final notifier = PosNotifier(repository, drafts);
  notifier.state = notifier.state.copyWith(
    profiles: await repository.getPosProfiles(),
  );
  await notifier.startB2bOrder(_branchCustomer());
  await _flush(); // the config fetch startB2bOrder fires
  final applied = await notifier.setCommercialPolicyByOrderPurpose(purpose);
  expect(applied, isTrue);
  notifier.markB2bSetupComplete();
  return (notifier, repository, drafts);
}

void main() {
  group('PosState factory rules', () {
    test('the switch is offered only for enabled && allowed B2B Supply', () {
      final base = PosState(selectedCommercialPolicy: _b2bSupply);
      expect(base.canShipFromFactory, isFalse, reason: 'no config loaded');
      expect(
        base.copyWith(factoryFulfilment: _factoryOn).canShipFromFactory,
        isTrue,
      );
      expect(
        base
            .copyWith(
              factoryFulfilment: const FactoryFulfilmentConfig(
                enabled: true,
                allowed: false,
              ),
            )
            .canShipFromFactory,
        isFalse,
      );
      expect(
        base
            .copyWith(
              factoryFulfilment: const FactoryFulfilmentConfig(
                enabled: false,
                allowed: true,
              ),
            )
            .canShipFromFactory,
        isFalse,
      );
      expect(
        PosState(
          selectedCommercialPolicy: _sample,
          factoryFulfilment: _factoryOn,
        ).canShipFromFactory,
        isFalse,
      );
    });

    test('leaving B2B Supply turns the switch off; staying keeps it', () {
      final on = PosState(
        selectedCommercialPolicy: _b2bSupply,
        factoryFulfilment: _factoryOn,
      ).copyWith(fulfilFromFactory: true);
      expect(on.shipsFromFactory, isTrue);
      expect(on.catalogFromFactory, isTrue);

      expect(on.copyWith(cartItems: const []).fulfilFromFactory, isTrue);
      expect(
        on.copyWith(selectedCommercialPolicy: _sample).fulfilFromFactory,
        isFalse,
      );
      expect(
        on.copyWith(clearSelectedCommercialPolicy: true).fulfilFromFactory,
        isFalse,
      );
      // A policy that is not B2B Supply can never switch it on.
      expect(
        PosState(
          selectedCommercialPolicy: _sample,
        ).copyWith(fulfilFromFactory: true).fulfilFromFactory,
        isFalse,
      );
    });

    test('an amendment reads its source order, not the switch', () {
      final amendment = PosState(
        isAmendmentDraft: true,
        amendmentSourceInvoiceId: 'INV-9',
        amendmentSourceFromFactory: true,
        factoryFulfilment: _factoryOn,
        selectedCommercialPolicy: _b2bSupply,
      );
      expect(amendment.canShipFromFactory, isFalse);
      expect(amendment.catalogFromFactory, isTrue);
      expect(
        amendment
            .copyWith(clearAmendmentSourceInvoiceId: true)
            .amendmentSourceFromFactory,
        isNull,
      );
    });

    test('amendmentSourceFromFactoryOf reads the card JSON', () {
      expect(PosNotifier.amendmentSourceFromFactoryOf({'from_factory': true}),
          isTrue);
      expect(PosNotifier.amendmentSourceFromFactoryOf({'from_factory': 0}),
          isFalse);
      expect(
        PosNotifier.amendmentSourceFromFactoryOf({
          'custom_fulfilment_warehouse': 'Finished Goods - J',
        }),
        isTrue,
      );
      expect(
        PosNotifier.amendmentSourceFromFactoryOf({
          'custom_fulfilment_warehouse': null,
        }),
        isFalse,
      );
      expect(PosNotifier.amendmentSourceFromFactoryOf({'name': 'INV'}), isNull);
    });
  });

  group('PosNotifier factory flow', () {
    test('turning it on re-reads the catalog with from_factory', () async {
      final (notifier, repository, _) = await _b2bSupplyOrder();
      addTearDown(notifier.dispose);
      expect(notifier.state.canShipFromFactory, isTrue);
      expect(repository.itemsFromFactory.last, isFalse);

      await notifier.setFulfilFromFactory(true);

      expect(notifier.state.fulfilFromFactory, isTrue);
      expect(repository.itemsFromFactory.last, isTrue);
      expect(repository.bundlesFromFactory.last, isTrue);
      expect(notifier.state.items.single['actual_qty'], 400.0);
      expect(notifier.state.b2bSetupComplete, isTrue);

      await notifier.setFulfilFromFactory(false);
      expect(repository.itemsFromFactory.last, isFalse);
      expect(notifier.state.items.single['actual_qty'], 3.0);
    });

    test('refused for a purpose other than B2B Supply', () async {
      final (notifier, repository, _) = await _b2bSupplyOrder(
        purpose: 'Sample - Courier',
      );
      addTearDown(notifier.dispose);
      final reads = repository.itemsFromFactory.length;

      await notifier.setFulfilFromFactory(true);

      expect(notifier.state.canShipFromFactory, isFalse);
      expect(notifier.state.fulfilFromFactory, isFalse);
      expect(repository.itemsFromFactory.length, reads);
    });

    test('refused when the server does not allow this user', () async {
      final repository = _FactoryPosRepository()
        ..config = const FactoryFulfilmentConfig(enabled: true, allowed: false);
      final notifier = PosNotifier(repository, _MemoryDraftRepository());
      addTearDown(notifier.dispose);
      notifier.state = notifier.state.copyWith(
        profiles: await repository.getPosProfiles(),
      );
      await notifier.startB2bOrder(_branchCustomer());
      await _flush();
      await notifier.setCommercialPolicyByOrderPurpose('B2B Supply');

      await notifier.setFulfilFromFactory(true);

      expect(notifier.state.canShipFromFactory, isFalse);
      expect(notifier.state.fulfilFromFactory, isFalse);
    });

    test('checkout sends fulfil_from_factory only when it is on', () async {
      final (notifier, repository, _) = await _b2bSupplyOrder();
      addTearDown(notifier.dispose);
      await notifier.setFulfilFromFactory(true);
      notifier.setPickup(true);
      expect(notifier.addToCart(notifier.state.items.single), isTrue);

      await notifier.checkout();

      expect(notifier.state.error, isNull);
      expect(repository.createFulfil, [true]);
      // The order is reset, and the switch with it.
      expect(notifier.state.fulfilFromFactory, isFalse);
    });

    test('checkout of an ordinary B2B Supply order sends false', () async {
      final (notifier, repository, _) = await _b2bSupplyOrder();
      addTearDown(notifier.dispose);
      notifier.setPickup(true);
      expect(notifier.addToCart(notifier.state.items.single), isTrue);

      await notifier.checkout();

      expect(repository.createFulfil, [false]);
    });

    test('switching the retail purpose away resets it and reloads the branch '
        'stock', () async {
      final repository = _FactoryPosRepository();
      final notifier = PosNotifier(repository, _MemoryDraftRepository());
      addTearDown(notifier.dispose);
      notifier.state = notifier.state.copyWith(
        selectedProfile: const {'name': 'Nasr city'},
        availableCommercialPolicies: const [_b2bSupply, _sample],
        selectedCommercialPolicy: _b2bSupply,
        factoryFulfilment: _factoryOn,
        fulfilFromFactory: true,
      );
      expect(notifier.state.shipsFromFactory, isTrue);

      await notifier.setCommercialPolicy(null);

      expect(notifier.state.fulfilFromFactory, isFalse);
      expect(repository.itemsFromFactory, isNotEmpty);
      expect(repository.itemsFromFactory.last, isFalse);
    });

    test('the switch survives a draft save and restore', () async {
      final (notifier, _, drafts) = await _b2bSupplyOrder();
      addTearDown(notifier.dispose);
      await notifier.setFulfilFromFactory(true);
      expect(notifier.addToCart(notifier.state.items.single), isTrue);
      await notifier.testInvokePersistCurrentCart();
      final savedId = notifier.state.currentDraftId!;
      expect(drafts.saved.single.fulfilFromFactory, isTrue);

      notifier.newDraft();
      expect(notifier.state.fulfilFromFactory, isFalse);
      await notifier.switchDraft(savedId);

      expect(notifier.state.fulfilFromFactory, isTrue);
      expect(notifier.state.shipsFromFactory, isTrue);
    });
  });

  group('DraftCart', () {
    test('round-trips both factory flags', () {
      final now = DateTime(2026, 12, 10, 9);
      final draft = DraftCart(
        id: 'D1',
        label: 'Cafe',
        cartItems: const [],
        isPickup: false,
        createdAt: now,
        updatedAt: now,
        fulfilFromFactory: true,
        amendmentSourceInvoiceId: 'INV-9',
        amendmentSourceFromFactory: true,
      );

      final restored = DraftCart.fromMap(draft.toMap());

      expect(restored.fulfilFromFactory, isTrue);
      expect(restored.amendmentSourceFromFactory, isTrue);
    });

    test('a draft saved before the switch existed reads as off', () {
      final restored = DraftCart.fromMap({
        'id': 'OLD',
        'label': 'Old',
        'cart_items': '[]',
        'is_pickup': false,
      });
      expect(restored.fulfilFromFactory, isFalse);
      expect(restored.amendmentSourceFromFactory, isNull);
    });
  });

  group('PosRepository wire format', () {
    late MockDio dio;
    late PosRepository repository;

    setUp(() {
      dio = MockDio();
      repository = PosRepository(dio);
    });

    test('create_pos_invoice carries fulfil_from_factory=1 when on', () async {
      dio.setResponse(
        '/api/method/jarz_pos.api.invoices.create_pos_invoice',
        createSuccessResponse(data: {'name': 'INV-1'}),
      );
      await repository.createInvoice(
        posProfile: 'Nasr city',
        items: const [
          {'item_code': 'JAR', 'quantity': 1, 'rate': 50.0},
        ],
        fulfilFromFactory: true,
      );
      await repository.createInvoice(
        posProfile: 'Nasr city',
        items: const [
          {'item_code': 'JAR', 'quantity': 1, 'rate': 50.0},
        ],
      );

      expect(dio.requestLog[0]['data']['fulfil_from_factory'], 1);
      expect(
        (dio.requestLog[1]['data'] as Map).containsKey('fulfil_from_factory'),
        isFalse,
      );
    });

    test('an amendment states the card value, or leaves it out', () async {
      dio.setResponse(
        '/api/method/jarz_pos.api.manager.submit_invoice_amendment',
        createSuccessResponse(data: {'success': true, 'name': 'INV-1-1'}),
      );
      for (final value in [true, false, null]) {
        await repository.submitInvoiceAmendment(
          sourceInvoiceId: 'INV-1',
          posProfile: 'Nasr city',
          items: const [
            {'item_code': 'JAR', 'quantity': 1, 'rate': 50.0},
          ],
          fulfilFromFactory: value,
        );
      }
      final sent = [
        for (final request in dio.requestLog)
          (request['data'] as Map)['fulfil_from_factory'],
      ];
      expect(sent, [1, 0, null]);
      expect(
        (dio.requestLog[2]['data'] as Map).containsKey('fulfil_from_factory'),
        isFalse,
      );
    });

    test('products and bundles send from_factory=1 only when asked', () async {
      dio.setResponse(
        '/api/method/jarz_pos.api.pos.get_profile_products',
        createSuccessResponse(
          data: [
            {
              'id': 'JAR',
              'name': 'Jar',
              'qty': 37,
              'factory_actual_qty': 40,
              'factory_committed_qty': 3,
            },
          ],
        ),
      );
      dio.setResponse(
        '/api/method/jarz_pos.api.pos.get_profile_bundles',
        createSuccessResponse(data: []),
      );

      final items = await repository.getItems('Nasr city', fromFactory: true);
      await repository.getBundles('Nasr city', fromFactory: true);
      await repository.getItems('Nasr city');

      expect(dio.requestLog[0]['data']['from_factory'], 1);
      expect(dio.requestLog[1]['data']['from_factory'], 1);
      expect(
        (dio.requestLog[2]['data'] as Map).containsKey('from_factory'),
        isFalse,
      );
      // `qty` is the available figure to show; the reserved part rides along.
      expect(items.single['actual_qty'], 37);
      expect(items.single['factory_committed_qty'], 3.0);
    });

    test('config parses the server answer and fails closed', () async {
      dio.setResponse(
        '/api/method/jarz_pos.api.factory_fulfilment.get_factory_fulfilment_config',
        createSuccessResponse(
          data: {
            'enabled': true,
            'warehouse': 'Finished Goods - J',
            'allowed': 1,
          },
        ),
      );
      final config = await repository.getFactoryFulfilmentConfig();
      expect(config.isAvailable, isTrue);
      expect(config.warehouse, 'Finished Goods - J');

      final failing = PosRepository(MockDio()); // unregistered path -> 404
      final fallback = await failing.getFactoryFulfilmentConfig();
      expect(fallback.isAvailable, isFalse);
    });
  });

  group('ShipFromFactorySwitch', () {
    Future<PosNotifier> pump(WidgetTester tester, PosState state) async {
      final notifier = PosNotifier(
        _FactoryPosRepository(),
        _MemoryDraftRepository(),
      );
      notifier.state = state;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [posNotifierProvider.overrideWith((ref) => notifier)],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: ShipFromFactorySwitch()),
          ),
        ),
      );
      await tester.pump();
      return notifier;
    }

    testWidgets('shown for an allowed B2B Supply order', (tester) async {
      await pump(
        tester,
        PosState(
          selectedCommercialPolicy: _b2bSupply,
          factoryFulfilment: _factoryOn,
        ),
      );
      expect(find.text('Ship from factory'), findsOneWidget);
    });

    testWidgets('hidden for another purpose or without permission', (
      tester,
    ) async {
      await pump(
        tester,
        PosState(selectedCommercialPolicy: _sample, factoryFulfilment: _factoryOn),
      );
      expect(find.text('Ship from factory'), findsNothing);

      await pump(
        tester,
        PosState(
          selectedCommercialPolicy: _b2bSupply,
          factoryFulfilment: const FactoryFulfilmentConfig(
            enabled: true,
            allowed: false,
          ),
        ),
      );
      expect(find.text('Ship from factory'), findsNothing);
    });
  });
}
