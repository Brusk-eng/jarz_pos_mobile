// Factory Desk cards on the Kanban (topic factory-desk): the desk books a
// date (stored 10:00 for 12 hours) or a customer's window, not a slot, so a
// desk card is late only once the window ENDS. Branch cards, phase-1
// factory-shipped ones included, keep the slot start as the deadline.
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
import 'package:jarz_pos/src/features/kanban/widgets/invoice_card_widget.dart';
import 'package:jarz_pos/src/features/manager/state/manager_providers.dart';
import 'package:jarz_pos/src/features/pos/state/factory_fulfilment_providers.dart';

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

const _desks = {'Factory Desk'};

InvoiceCard _card({
  required String posProfile,
  String deliveryTimeFrom = '10:00:00',
  dynamic deliveryDuration = 43200,
  bool fromFactory = false,
}) {
  return InvoiceCard.fromJson({
    'name': 'ACC-SINV-2026-00077',
    'customer_name': 'Cafe Branch',
    'customer': 'CUST-B2B',
    'territory': 'Maadi',
    'status': 'Received',
    'posting_date': '2026-12-14',
    'grand_total': 900,
    'net_total': 900,
    'total_taxes_and_charges': 0,
    'items': const [],
    'outstanding_amount': 0,
    'docstatus': 1,
    'delivery_date': '2026-12-14',
    'delivery_time_from': deliveryTimeFrom,
    'delivery_duration': deliveryDuration,
    'custom_kanban_profile': posProfile,
    if (fromFactory) 'custom_fulfilment_warehouse': 'Finished Goods - J',
    if (fromFactory) 'from_factory': 1,
  });
}

DateTime _at(int hour, [int minute = 0]) =>
    DateTime(2026, 12, 14, hour, minute);

void main() {
  group('desk card', () {
    final desk = _card(posProfile: 'Factory Desk');

    test('is recognised by its profile', () {
      expect(desk.isOnFactoryDesk(_desks), isTrue);
      expect(desk.isOnFactoryDesk(const {}), isFalse);
      expect(_card(posProfile: 'Nasr city').isOnFactoryDesk(_desks), isFalse);
    });

    test('a date-only order (10:00 for 12 h) is not late at noon', () {
      expect(
        desk.deliveryUrgencyAt(_at(12), factoryDesk: true),
        DeliveryUrgency.none,
      );
      expect(desk.deliveryDeadline(factoryDesk: true), _at(22));
    });

    test('due soon is measured from the end', () {
      expect(
        desk.deliveryUrgencyAt(_at(19, 59), factoryDesk: true),
        DeliveryUrgency.none,
      );
      expect(
        desk.deliveryUrgencyAt(_at(20, 30), factoryDesk: true),
        DeliveryUrgency.dueSoon,
      );
    });

    test('is late once the window has ended', () {
      expect(
        desk.deliveryUrgencyAt(_at(22, 30), factoryDesk: true),
        DeliveryUrgency.late,
      );
    });

    test('an HH:MM:SS duration reads the same as seconds', () {
      final card = _card(posProfile: 'Factory Desk', deliveryDuration: '12:00:00');
      expect(card.deliveryDeadline(factoryDesk: true), _at(22));
      expect(
        card.deliveryUrgencyAt(_at(12), factoryDesk: true),
        DeliveryUrgency.none,
      );
    });

    test('an explicit window ends where it ends', () {
      final card = _card(
        posProfile: 'Factory Desk',
        deliveryTimeFrom: '09:00:00',
        deliveryDuration: 3 * 3600,
      );
      expect(card.deliveryDeadline(factoryDesk: true), _at(12));
      expect(
        card.deliveryUrgencyAt(_at(11), factoryDesk: true),
        DeliveryUrgency.dueSoon,
      );
      expect(
        card.deliveryUrgencyAt(_at(12, 5), factoryDesk: true),
        DeliveryUrgency.late,
      );
    });

    test('no duration falls back to the start', () {
      final card = _card(posProfile: 'Factory Desk', deliveryDuration: null);
      expect(card.deliveryDeadline(factoryDesk: true), _at(10));
    });
  });

  group('branch card is unchanged', () {
    for (final fromFactory in [false, true]) {
      test('slot start is the deadline (from_factory: $fromFactory)', () {
        final card = _card(posProfile: 'Nasr city', fromFactory: fromFactory);
        expect(card.isOnFactoryDesk(_desks), isFalse);
        expect(card.deliveryDeadline(), _at(10));
        expect(card.deliveryUrgencyAt(_at(9)), DeliveryUrgency.dueSoon);
        expect(card.deliveryUrgencyAt(_at(12)), DeliveryUrgency.late);
        expect(
          card.deliveryUrgencyAt(_at(12)),
          card.deliveryUrgencyAt(_at(12), factoryDesk: false),
        );
      });
    }
  });

  group('card widget', () {
    Future<void> pump(
      WidgetTester tester,
      InvoiceCard invoice, {
      required DateTime now,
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
            factoryDeskProfileNamesProvider.overrideWithValue(_desks),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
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
                  SizedBox(
                    width: 380,
                    child: InvoiceCardWidget(invoice: invoice),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    testWidgets('a desk card at noon carries no Late strip', (tester) async {
      await pump(tester, _card(posProfile: 'Factory Desk'), now: _at(12));
      expect(find.byKey(const ValueKey('delivery-urgency-late')), findsNothing);
      expect(find.textContaining('Late'), findsNothing);
    });

    testWidgets('a desk card after 22:00 is late, counted from the end', (
      tester,
    ) async {
      await pump(tester, _card(posProfile: 'Factory Desk'), now: _at(22, 30));
      expect(find.byKey(const ValueKey('delivery-urgency-late')), findsOneWidget);
      expect(find.text('Late 30 min'), findsOneWidget);
    });

    testWidgets('a branch card at noon is late from its start', (tester) async {
      await pump(tester, _card(posProfile: 'Nasr city'), now: _at(12));
      expect(find.byKey(const ValueKey('delivery-urgency-late')), findsOneWidget);
      expect(find.text('Late 2h'), findsOneWidget);
    });
  });
}
