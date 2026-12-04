// Late (red) / due-soon (yellow) cue on the Kanban card.
//
// Branch staff asked to see at a glance which orders should already have left
// and which leave within two hours. The rule: an order not yet Out for Delivery
// is late once its delivery slot starts, and due soon in the two hours before.
// Moving the slot re-judges the card against the new time.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/repositories/customer_address_repository.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/kanban/models/kanban_models.dart';
import 'package:jarz_pos/src/features/kanban/providers/kanban_clock_provider.dart';
import 'package:jarz_pos/src/features/kanban/providers/kanban_provider.dart';
import 'package:jarz_pos/src/features/kanban/services/kanban_service.dart';
import 'package:jarz_pos/src/features/kanban/widgets/delivery_urgency_strip.dart';
import 'package:jarz_pos/src/features/kanban/widgets/invoice_card_widget.dart';
import 'package:jarz_pos/src/features/manager/state/manager_providers.dart';

class _FakeKanbanNotifier extends StateNotifier<KanbanState>
    implements KanbanNotifier {
  _FakeKanbanNotifier() : super(KanbanState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeKanbanService implements KanbanService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAddressRepository implements CustomerAddressRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// 4 Dec 2026, 14:00 local — the slot below starts at 15:00.
final _now = DateTime(2026, 12, 4, 14, 0);

InvoiceCard _card({
  String status = 'Received',
  String? deliveryDate = '2026-12-04',
  String? deliveryTimeFrom = '15:00:00',
  bool isPickup = false,
  bool isReturn = false,
  int? docstatusValue = 1,
}) {
  return InvoiceCard(
    id: 'ACC-SINV-2026-00042',
    invoiceIdShort: '42',
    customerName: 'Sarah Johnson',
    customer: 'CUST-0042',
    territory: 'Maadi',
    status: status,
    postingDate: '2026-12-04',
    grandTotal: 450,
    netTotal: 450,
    totalTaxesAndCharges: 0,
    fullAddress: '12 Nile St, Maadi, Cairo',
    items: const [],
    requiresAcceptanceFlag: false,
    outstandingAmount: 0,
    isPickup: isPickup,
    isReturn: isReturn,
    docstatusValue: docstatusValue,
    deliveryDate: deliveryDate,
    deliveryTimeFrom: deliveryTimeFrom,
  );
}

Future<void> _pumpCard(
  WidgetTester tester,
  InvoiceCard invoice, {
  required DateTime now,
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(800, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        kanbanProvider.overrideWith((ref) => _FakeKanbanNotifier()),
        isLineManagerProvider.overrideWithValue(false),
        canActAsLineManagerProvider.overrideWithValue(false),
        managerAccessProvider.overrideWith((ref) => false),
        kanbanServiceProvider.overrideWithValue(_FakeKanbanService()),
        customerAddressRepositoryProvider
            .overrideWithValue(_FakeAddressRepository()),
        kanbanClockProvider.overrideWith((ref) => Stream.value(now)),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ListView(
            children: [
              SizedBox(width: 380, child: InvoiceCardWidget(invoice: invoice)),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Color? _cardBorder(WidgetTester tester) {
  final card = tester.widget<Card>(find.byType(Card).first);
  final shape = card.shape as RoundedRectangleBorder;
  return shape.side.color;
}

void main() {
  group('deliveryUrgencyAt', () {
    test('more than two hours ahead: no cue', () {
      expect(_card(deliveryTimeFrom: '16:30:00').deliveryUrgencyAt(_now),
          DeliveryUrgency.none);
    });

    test('exactly two hours ahead: due soon', () {
      expect(_card(deliveryTimeFrom: '16:00:00').deliveryUrgencyAt(_now),
          DeliveryUrgency.dueSoon);
    });

    test('within two hours: due soon', () {
      expect(_card().deliveryUrgencyAt(_now), DeliveryUrgency.dueSoon);
    });

    test('at the slot start and not out: late', () {
      expect(_card(deliveryTimeFrom: '14:00').deliveryUrgencyAt(_now),
          DeliveryUrgency.late);
    });

    test('a slot from yesterday still in Received: late', () {
      expect(
        _card(deliveryDate: '2026-12-03', deliveryTimeFrom: '20:00:00')
            .deliveryUrgencyAt(_now),
        DeliveryUrgency.late,
      );
    });

    test('moving the slot later clears the red', () {
      final late = _card(deliveryTimeFrom: '13:00:00');
      expect(late.deliveryUrgencyAt(_now), DeliveryUrgency.late);
      final moved = late.copyWith(deliveryTimeFrom: '18:00:00');
      expect(moved.deliveryUrgencyAt(_now), DeliveryUrgency.none);
    });

    for (final status in [
      'Out for Delivery',
      'Delivered',
      'Cancelled',
      'Returned',
    ]) {
      test('$status is never flagged', () {
        expect(
          _card(status: status, deliveryTimeFrom: '10:00:00')
              .deliveryUrgencyAt(_now),
          DeliveryUrgency.none,
        );
      });
    }

    for (final status in ['Received', 'In Progress', 'Preparing', 'Ready']) {
      test('$status past its slot is late', () {
        expect(
          _card(status: status, deliveryTimeFrom: '10:00:00')
              .deliveryUrgencyAt(_now),
          DeliveryUrgency.late,
        );
      });
    }

    test('pickup, return and cancelled invoices are never flagged', () {
      expect(_card(isPickup: true, deliveryTimeFrom: '10:00')
          .deliveryUrgencyAt(_now), DeliveryUrgency.none);
      expect(_card(isReturn: true, deliveryTimeFrom: '10:00')
          .deliveryUrgencyAt(_now), DeliveryUrgency.none);
      expect(_card(docstatusValue: 2, deliveryTimeFrom: '10:00')
          .deliveryUrgencyAt(_now), DeliveryUrgency.none);
    });

    test('no delivery slot: no cue', () {
      expect(_card(deliveryDate: null).deliveryUrgencyAt(_now),
          DeliveryUrgency.none);
      expect(_card(deliveryTimeFrom: '').deliveryUrgencyAt(_now),
          DeliveryUrgency.none);
    });
  });

  group('deliveryUrgencyText', () {
    final start = DateTime(2026, 12, 4, 15, 0);

    test('late in minutes, hours and days', () {
      String late(DateTime now) => deliveryUrgencyText(
          urgency: DeliveryUrgency.late, start: start, now: now, arabic: false);
      expect(late(DateTime(2026, 12, 4, 15, 0)), 'Late 1 min');
      expect(late(DateTime(2026, 12, 4, 15, 25)), 'Late 25 min');
      expect(late(DateTime(2026, 12, 4, 17, 0)), 'Late 2h');
      expect(late(DateTime(2026, 12, 4, 17, 10)), 'Late 2h 10m');
      expect(late(DateTime(2026, 12, 6, 16, 0)), 'Late 2d');
    });

    test('due soon', () {
      expect(
        deliveryUrgencyText(
            urgency: DeliveryUrgency.dueSoon,
            start: start,
            now: DateTime(2026, 12, 4, 13, 40),
            arabic: false),
        'Due in 1h 20m',
      );
    });

    test('Arabic', () {
      expect(
        deliveryUrgencyText(
            urgency: DeliveryUrgency.late,
            start: start,
            now: DateTime(2026, 12, 4, 15, 25),
            arabic: true),
        'متأخر 25 د',
      );
      expect(
        deliveryUrgencyText(
            urgency: DeliveryUrgency.dueSoon,
            start: start,
            now: DateTime(2026, 12, 4, 14, 0),
            arabic: true),
        'يخرج خلال 1 س',
      );
    });
  });

  group('card', () {
    testWidgets('a late order gets a red border and a "Late" strip',
        (tester) async {
      await _pumpCard(tester, _card(deliveryTimeFrom: '13:35:00'), now: _now);
      expect(_cardBorder(tester), deliveryUrgencyColor(DeliveryUrgency.late));
      expect(find.text('Late 25 min'), findsOneWidget);
    });

    testWidgets('an order due within two hours gets a yellow border',
        (tester) async {
      await _pumpCard(tester, _card(), now: _now);
      expect(
          _cardBorder(tester), deliveryUrgencyColor(DeliveryUrgency.dueSoon));
      expect(find.text('Due in 1h'), findsOneWidget);
    });

    testWidgets('an order due later today stays plain', (tester) async {
      await _pumpCard(tester, _card(deliveryTimeFrom: '19:00:00'), now: _now);
      expect(find.byType(DeliveryUrgencyStrip), findsNothing);
      expect(_cardBorder(tester), isNot(deliveryUrgencyColor(DeliveryUrgency.late)));
    });

    testWidgets('an order already out for delivery stays plain',
        (tester) async {
      await _pumpCard(
        tester,
        _card(status: 'Out for Delivery', deliveryTimeFrom: '10:00:00'),
        now: _now,
      );
      expect(find.byType(DeliveryUrgencyStrip), findsNothing);
    });

    testWidgets('Arabic strip', (tester) async {
      await _pumpCard(tester, _card(deliveryTimeFrom: '13:35:00'),
          now: _now, locale: const Locale('ar'));
      expect(find.text('متأخر 25 د'), findsOneWidget);
    });
  });
}
