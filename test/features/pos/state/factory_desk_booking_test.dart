// "Book from factory" (topic factory-desk): a B2B order booked on the Factory
// Desk profile. Its purpose can only be B2B Supply, it has no slot grid (a
// date plus an optional window, sent on the fields a branch order uses), no
// "Ship from factory" switch, and the POS goes back to its branch afterwards.
// The desk is never auto-selected as the only branch.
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
import 'package:jarz_pos/src/features/pos/domain/models/delivery_slot.dart';
import 'package:jarz_pos/src/features/pos/domain/models/desk_delivery.dart';
import 'package:jarz_pos/src/features/pos/presentation/widgets/desk_delivery_picker.dart';
import 'package:jarz_pos/src/features/pos/presentation/widgets/ship_from_factory_switch.dart';
import 'package:jarz_pos/src/features/pos/state/pos_notifier.dart';

const _branch = {'name': 'Nasr city', 'profile_type': 'Branch'};
const _desk = {'name': 'Factory Desk', 'profile_type': 'Factory Desk'};

const _b2bSupply = CommercialPolicy(
  name: 'POL-B2B',
  policyName: 'B2B Supply',
  orderPurpose: 'B2B Supply',
);

const _deskOn = FactoryFulfilmentConfig(
  enabled: true,
  warehouse: 'Finished Goods - J',
  allowed: true,
  deskSupported: true,
  deskEnabled: true,
  deskProfile: 'Factory Desk',
  deskMember: true,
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

class _Invoice {
  _Invoice({
    required this.posProfile,
    required this.start,
    required this.end,
    required this.explicit,
    required this.orderPurpose,
    required this.fulfilFromFactory,
  });

  final String posProfile;
  final String? start;
  final String? end;
  final bool explicit;
  final String? orderPurpose;
  final bool fulfilFromFactory;
}

class _DeskPosRepository extends PosRepository {
  _DeskPosRepository() : super(Dio());

  List<Map<String, dynamic>> profiles = [
    Map<String, dynamic>.from(_branch),
    Map<String, dynamic>.from(_desk),
  ];
  FactoryFulfilmentConfig config = _deskOn;
  final catalogProfiles = <String>[];
  final slotProfiles = <String>[];
  final invoices = <_Invoice>[];

  @override
  Future<FactoryFulfilmentConfig> getFactoryFulfilmentConfig() async => config;

  @override
  Future<List<Map<String, dynamic>>> getPosProfiles() async =>
      [for (final p in profiles) Map<String, dynamic>.from(p)];

  @override
  Future<List<DeliverySlot>> getDeliverySlots(String posProfile) async {
    slotProfiles.add(posProfile);
    return const [];
  }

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
    catalogProfiles.add(posProfile);
    return [
      {
        'name': 'JAR',
        'item_name': 'Jar',
        'rate': 50.0,
        'price_list_rate': 50.0,
        'actual_qty': 400.0,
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
  }) async => const [];

  @override
  Future<List<Map<String, dynamic>>> getPosPriceLists(
    String posProfile,
  ) async => const [];

  @override
  Future<List<CommercialPolicy>> getCommercialPolicies(
    String posProfile,
  ) async => const [_b2bSupply];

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
    invoices.add(
      _Invoice(
        posProfile: posProfile,
        start: requiredDeliveryDatetime,
        end: deliveryEndDatetime,
        explicit: deliverySlotExplicit,
        orderPurpose: orderPurpose,
        fulfilFromFactory: fulfilFromFactory,
      ),
    );
    return {'name': 'INV-1'};
  }
}

Map<String, dynamic> _customer() => const {
  'name': 'CUST-B2B',
  'customer_name': 'Cafe Branch',
  'selected_shipping_address_name': 'CUST-B2B-Nasr',
  'selected_shipping_address_territory': 'Nasr City',
  'selected_shipping_address_territory_pos_profile': 'Nasr city',
};

Future<void> _flush([int times = 5]) async {
  for (var i = 0; i < times; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// The POS on the Nasr city branch, then "Book from factory" for a customer
/// whose address belongs to Nasr city.
Future<(PosNotifier, _DeskPosRepository)> _deskOrder() async {
  final repository = _DeskPosRepository();
  final notifier = PosNotifier(repository, _MemoryDraftRepository());
  notifier.state = notifier.state.copyWith(
    profiles: await repository.getPosProfiles(),
  );
  await notifier.selectProfile(Map<String, dynamic>.from(_branch));
  await notifier.startB2bOrder(_customer(), deskProfile: 'Factory Desk');
  await _flush(); // the config fetch startB2bOrder fires
  final applied = await notifier.setCommercialPolicyByOrderPurpose(
    'B2B Supply',
  );
  expect(applied, isTrue);
  notifier.markB2bSetupComplete();
  return (notifier, repository);
}

void main() {
  group('DeskDelivery', () {
    test('a date alone is the date at 00:00 with no end', () {
      final slot = DeskDelivery(date: DateTime(2026, 12, 14, 15, 30)).toSlot();
      expect(slot.datetime, '2026-12-14 00:00:00');
      expect(slot.endDatetime, '');
      expect(slot.isOperatorChoice, isTrue);
    });

    test('a window sets the start and the end on that date', () {
      final slot = DeskDelivery(
        date: DateTime(2026, 12, 14),
        fromMinutes: 10 * 60,
        toMinutes: 13 * 60 + 30,
      ).toSlot();
      expect(slot.datetime, '2026-12-14 10:00:00');
      expect(slot.endDatetime, '2026-12-14 13:30:00');
      final back = DeskDelivery.fromSlot(slot)!;
      expect(back.hasWindow, isTrue);
      expect(back.fromMinutes, 600);
      expect(back.toMinutes, 810);
      expect(DeskDelivery.fromSlot(back.withoutWindow().toSlot())!.hasWindow,
          isFalse);
    });

    test('a window must end after it starts', () {
      expect(DeskDelivery.isValidWindow(600, 660), isTrue);
      expect(DeskDelivery.isValidWindow(660, 600), isFalse);
      expect(DeskDelivery.isValidWindow(600, 600), isFalse);
    });
  });

  group('PosState desk rules', () {
    test('the phase-1 switch is retired on branches once the desk is on', () {
      final branchOrder = PosState(
        selectedProfile: _branch,
        selectedCommercialPolicy: _b2bSupply,
        factoryFulfilment: const FactoryFulfilmentConfig(
          enabled: true,
          allowed: true,
        ),
      );
      expect(branchOrder.canShipFromFactory, isTrue, reason: 'desk off');
      expect(
        branchOrder.copyWith(factoryFulfilment: _deskOn).canShipFromFactory,
        isFalse,
      );
    });

    test('the desk profile has no ship-from switch and uses a date', () {
      final onDesk = PosState(
        selectedProfile: _desk,
        selectedCommercialPolicy: _b2bSupply,
        factoryFulfilment: const FactoryFulfilmentConfig(
          enabled: true,
          allowed: true,
        ),
      );
      expect(onDesk.usesDeskDelivery, isTrue);
      expect(onDesk.canShipFromFactory, isFalse);
      expect(PosState(selectedProfile: _branch).usesDeskDelivery, isFalse);
    });

    test('leaving B2B mode drops the desk booking', () {
      final booking = PosState(
        isB2bOrder: true,
        deskProfileName: 'Factory Desk',
      );
      expect(booking.isDeskBooking, isTrue);
      expect(booking.copyWith(isB2bOrder: false).deskProfileName, isNull);
      expect(booking.copyWith(cartItems: const []).isDeskBooking, isTrue);
    });
  });

  group('Book from factory', () {
    test('books on the desk as B2B Supply, never a slot grid', () async {
      final (notifier, repository) = await _deskOrder();
      addTearDown(notifier.dispose);
      final state = notifier.state;

      expect(state.isDeskBooking, isTrue);
      expect(state.selectedProfile?['name'], 'Factory Desk');
      expect(state.boundB2bOrderPurpose, 'B2B Supply');
      expect(state.selectedCommercialPolicy?.orderPurpose, 'B2B Supply');
      expect(state.usesDeskDelivery, isTrue);
      expect(state.canShipFromFactory, isFalse);
      expect(repository.catalogProfiles.last, 'Factory Desk');
      expect(repository.slotProfiles, isNot(contains('Factory Desk')));
    });

    test('refuses any purpose but B2B Supply', () async {
      final repository = _DeskPosRepository();
      final notifier = PosNotifier(repository, _MemoryDraftRepository());
      addTearDown(notifier.dispose);
      notifier.state = notifier.state.copyWith(
        profiles: await repository.getPosProfiles(),
      );
      await notifier.startB2bOrder(_customer(), deskProfile: 'Factory Desk');
      await _flush();

      final applied = await notifier.setCommercialPolicyByOrderPurpose(
        'Sample - Courier',
      );

      expect(applied, isFalse);
      expect(notifier.state.b2bSetupComplete, isFalse);
    });

    test('checkout sends the date on the slot fields, no window', () async {
      final (notifier, repository) = await _deskOrder();
      addTearDown(notifier.dispose);
      notifier.setDeskDelivery(DeskDelivery(date: DateTime(2026, 12, 14)));
      expect(notifier.addToCart(notifier.state.items.single), isTrue);

      await notifier.checkout();

      expect(notifier.state.error, isNull);
      final invoice = repository.invoices.single;
      expect(invoice.posProfile, 'Factory Desk');
      expect(invoice.orderPurpose, 'B2B Supply');
      expect(invoice.start, '2026-12-14 00:00:00');
      expect(invoice.end, anyOf(isNull, isEmpty));
      expect(invoice.explicit, isTrue);
      // Implied by the desk: the phase-1 flag is not sent.
      expect(invoice.fulfilFromFactory, isFalse);
    });

    test('checkout sends a time window as start and end', () async {
      final (notifier, repository) = await _deskOrder();
      addTearDown(notifier.dispose);
      notifier.setDeskDelivery(
        DeskDelivery(
          date: DateTime(2026, 12, 15),
          fromMinutes: 9 * 60,
          toMinutes: 12 * 60,
        ),
      );
      expect(notifier.addToCart(notifier.state.items.single), isTrue);

      await notifier.checkout();

      final invoice = repository.invoices.single;
      expect(invoice.start, '2026-12-15 09:00:00');
      expect(invoice.end, '2026-12-15 12:00:00');
    });

    test('after the order the POS goes back to its branch', () async {
      final (notifier, repository) = await _deskOrder();
      addTearDown(notifier.dispose);
      notifier.setDeskDelivery(DeskDelivery(date: DateTime(2026, 12, 14)));
      expect(notifier.addToCart(notifier.state.items.single), isTrue);

      await notifier.checkout();
      await _flush(10);

      expect(notifier.state.isDeskBooking, isFalse);
      expect(notifier.state.selectedProfile?['name'], 'Nasr city');
      expect(repository.catalogProfiles.last, 'Nasr city');
    });

    test('a desk booking survives a draft round trip', () async {
      final (notifier, _) = await _deskOrder();
      addTearDown(notifier.dispose);
      final draft = DraftCart.fromMap(
        DraftCart(
          id: 'D1',
          label: 'x',
          cartItems: const [],
          isB2bOrder: true,
          isPickup: false,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          deskProfileName: notifier.state.deskProfileName,
        ).toMap(),
      );
      expect(draft.deskProfileName, 'Factory Desk');
      expect(
        DraftCart.fromMap(const {'id': 'old'}).deskProfileName,
        isNull,
        reason: 'drafts from before the desk read as branch orders',
      );
    });
  });

  group('the desk is never the only branch', () {
    test('loadProfiles auto-selects the one branch, never the desk', () async {
      final repository = _DeskPosRepository();
      final notifier = PosNotifier(repository, _MemoryDraftRepository());
      addTearDown(notifier.dispose);

      await notifier.loadProfiles();

      expect(notifier.state.selectedProfile?['name'], 'Nasr city');
    });

    test('a desk-only list selects nothing', () async {
      final repository = _DeskPosRepository()
        ..profiles = [Map<String, dynamic>.from(_desk)];
      final notifier = PosNotifier(repository, _MemoryDraftRepository());
      addTearDown(notifier.dispose);

      await notifier.loadProfiles();
      expect(notifier.state.selectedProfile, isNull);

      await notifier.refreshProfileList();
      expect(notifier.state.selectedProfile, isNull);
    });

    test('an older server (no profile_type) keeps single-profile select', () async {
      final repository = _DeskPosRepository()
        ..profiles = [
          {'name': 'Nasr city'},
        ];
      final notifier = PosNotifier(repository, _MemoryDraftRepository());
      addTearDown(notifier.dispose);

      await notifier.loadProfiles();

      expect(notifier.state.selectedProfile?['name'], 'Nasr city');
    });
  });

  group('widgets', () {
    Widget app(PosNotifier notifier, Widget child) => ProviderScope(
      overrides: [posNotifierProvider.overrideWith((ref) => notifier)],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );

    testWidgets('the phase-1 switch is hidden once the desk is on', (
      tester,
    ) async {
      final notifier = PosNotifier(
        _DeskPosRepository(),
        _MemoryDraftRepository(),
      );
      // The ProviderScope owns and disposes it.
      notifier.state = PosState(
        selectedProfile: _branch,
        selectedCommercialPolicy: _b2bSupply,
        factoryFulfilment: const FactoryFulfilmentConfig(
          enabled: true,
          allowed: true,
          deskSupported: true,
        ),
      );
      await tester.pumpWidget(app(notifier, const ShipFromFactorySwitch()));
      expect(find.text('Ship from factory'), findsOneWidget);

      notifier.state = notifier.state.copyWith(factoryFulfilment: _deskOn);
      await tester.pump();
      expect(find.text('Ship from factory'), findsNothing);
    });

    testWidgets('the desk picker shows the date and an optional window', (
      tester,
    ) async {
      DeskDelivery? changed;
      final slot = DeskDelivery(date: DateTime(2026, 12, 14)).toSlot();
      await tester.pumpWidget(
        app(
          PosNotifier(_DeskPosRepository(), _MemoryDraftRepository()),
          DeskDeliveryPicker(
            selectedSlot: slot,
            onChanged: (value) => changed = value,
          ),
        ),
      );
      expect(find.text('Delivery date'), findsOneWidget);
      expect(find.text('Mon 14 Dec 2026'), findsOneWidget);
      expect(find.text('Add a time window (optional)'), findsOneWidget);

      final withWindow = DeskDelivery(
        date: DateTime(2026, 12, 14),
        fromMinutes: 600,
        toMinutes: 720,
      ).toSlot();
      await tester.pumpWidget(
        app(
          PosNotifier(_DeskPosRepository(), _MemoryDraftRepository()),
          DeskDeliveryPicker(
            selectedSlot: withWindow,
            onChanged: (value) => changed = value,
          ),
        ),
      );
      expect(find.text('10:00 - 12:00'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('desk-delivery-window-clear')),
      );
      expect(changed?.hasWindow, isFalse);
      expect(changed?.dateText, '2026-12-14');
    });

    testWidgets('no date yet asks for one', (tester) async {
      await tester.pumpWidget(
        app(
          PosNotifier(_DeskPosRepository(), _MemoryDraftRepository()),
          DeskDeliveryPicker(selectedSlot: null, onChanged: (_) {}),
        ),
      );
      expect(find.text('Pick a delivery date'), findsOneWidget);
      expect(find.byKey(const ValueKey('desk-delivery-window')), findsNothing);
    });
  });
}
