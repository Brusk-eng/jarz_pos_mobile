// Late (red) / due-soon (yellow) cue on the Kanban card.
//
// Branch staff asked to see at a glance which orders should already have left
// and which leave within two hours. The rule: an order not yet Out for Delivery
// is late once its delivery slot starts, and due soon in the two hours before.
// Moving the slot re-judges the card against the new time.
library;

import 'dart:math' as math;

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

Card _card0(WidgetTester tester) => tester.widget<Card>(find.byType(Card).first);

Color? _cardBorder(WidgetTester tester) =>
    (_card0(tester).shape as RoundedRectangleBorder).side.color;

/// WCAG 2.x contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  double channel(double c) =>
      c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  double lum(Color c) =>
      0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
  final la = lum(a), lb = lum(b);
  final hi = math.max(la, lb), lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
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

    test('just under a day late: still late (red)', () {
      expect(
        _card(deliveryDate: '2026-12-03', deliveryTimeFrom: '14:01:00')
            .deliveryUrgencyAt(_now),
        DeliveryUrgency.late,
      );
    });

    test('a full day late: stale (dark red)', () {
      expect(
        _card(deliveryDate: '2026-12-03', deliveryTimeFrom: '14:00:00')
            .deliveryUrgencyAt(_now),
        DeliveryUrgency.stale,
      );
      expect(
        _card(deliveryDate: '2026-12-02', deliveryTimeFrom: '10:00:00')
            .deliveryUrgencyAt(_now),
        DeliveryUrgency.stale,
      );
    });

    test('a stale order already cancelled is not flagged', () {
      expect(
        _card(status: 'Cancelled', deliveryDate: '2026-12-01')
            .deliveryUrgencyAt(_now),
        DeliveryUrgency.none,
      );
    });

    test('a slot from yesterday evening still in Received: late', () {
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

    test('stale', () {
      String stale(DateTime now, {bool arabic = false}) => deliveryUrgencyText(
          urgency: DeliveryUrgency.stale, start: start, now: now, arabic: arabic);
      expect(stale(DateTime(2026, 12, 5, 15, 0)), '1 day overdue · check or cancel');
      expect(stale(DateTime(2026, 12, 6, 20, 0)), '2 days overdue · check or cancel');
      expect(stale(DateTime(2026, 12, 6, 20, 0), arabic: true),
          'متأخر يومين · راجِع أو ألغِ الطلب');
      expect(stale(DateTime(2026, 12, 9, 16, 0), arabic: true),
          'متأخر 5 أيام · راجِع أو ألغِ الطلب');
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

  group('contrast (WCAG AA, 4.5:1 for normal text)', () {
    for (final urgency in DeliveryUrgency.values.where((u) => u != DeliveryUrgency.none)) {
      test('${urgency.name} band text is readable', () {
        final p = deliveryUrgencyPalette(urgency)!;
        expect(_contrast(p.text, p.band), greaterThanOrEqualTo(4.5));
      });
    }

    test('the three levels are told apart by their bands', () {
      final bands = DeliveryUrgency.values
          .map(deliveryUrgencyPalette)
          .whereType<DeliveryUrgencyPalette>()
          .map((p) => p.band)
          .toList();
      for (var i = 0; i < bands.length; i++) {
        for (var j = i + 1; j < bands.length; j++) {
          expect(_contrast(bands[i], bands[j]), greaterThan(1.5));
        }
      }
    });

    test('card body text on the (untinted) white card stays AA', () {
      for (final c in [Colors.black87, Colors.grey[600]!, Colors.blue[700]!]) {
        final opaque = Color.alphaBlend(c, Colors.white);
        expect(_contrast(opaque, Colors.white), greaterThanOrEqualTo(4.5));
      }
    });
  });

  group('card', () {
    testWidgets('a late order gets a red border and a "Late" strip',
        (tester) async {
      await _pumpCard(tester, _card(deliveryTimeFrom: '13:35:00'), now: _now);
      expect(_cardBorder(tester), deliveryUrgencyPalette(DeliveryUrgency.late)!.border);
      expect(find.text('Late 25 min'), findsOneWidget);
    });

    testWidgets('an order due within two hours gets a yellow border',
        (tester) async {
      await _pumpCard(tester, _card(), now: _now);
      expect(
          _cardBorder(tester), deliveryUrgencyPalette(DeliveryUrgency.dueSoon)!.border);
      expect(find.text('Due in 1h'), findsOneWidget);
    });

    testWidgets('a day-old order gets the dark band and is not tinted',
        (tester) async {
      await _pumpCard(
        tester,
        _card(deliveryDate: '2026-12-02', deliveryTimeFrom: '10:00:00'),
        now: _now,
      );
      expect(_cardBorder(tester),
          deliveryUrgencyPalette(DeliveryUrgency.stale)!.border);
      expect(find.text('2 days overdue · check or cancel'), findsOneWidget);
      expect(_card0(tester).color, isNull);
    });

    testWidgets('red and yellow cards are not tinted either', (tester) async {
      await _pumpCard(tester, _card(deliveryTimeFrom: '13:35:00'), now: _now);
      expect(_card0(tester).color, isNull);
    });

    testWidgets('an order due later today stays plain', (tester) async {
      await _pumpCard(tester, _card(deliveryTimeFrom: '19:00:00'), now: _now);
      expect(find.byType(DeliveryUrgencyStrip), findsNothing);
      expect(_cardBorder(tester), isNot(deliveryUrgencyPalette(DeliveryUrgency.late)!.border));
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
