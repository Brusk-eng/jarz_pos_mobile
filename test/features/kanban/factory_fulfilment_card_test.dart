// Kanban side of factory-fulfilment: the card model reads `from_factory`, the
// card shows a "From factory" chip, the delivery-income amendment states the
// card's value, and a factory order's Out For Delivery shortage never opens
// the branch shortage dialog.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/l10n/app_localizations_en.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/core/repositories/customer_address_repository.dart';
import 'package:jarz_pos/src/core/widgets/ofd_shortage_dialog.dart';
import 'package:jarz_pos/src/features/kanban/models/kanban_models.dart';
import 'package:jarz_pos/src/features/kanban/providers/kanban_provider.dart';
import 'package:jarz_pos/src/features/kanban/services/kanban_service.dart';
import 'package:jarz_pos/src/features/kanban/widgets/invoice_card_widget.dart';
import 'package:jarz_pos/src/features/manager/state/manager_providers.dart';

import '../../helpers/mock_services.dart';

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
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getTerritories) {
      return Future<List<Map<String, dynamic>>>.value(const []);
    }
    return super.noSuchMethod(invocation);
  }
}

Map<String, dynamic> _cardJson([Map<String, dynamic> extra = const {}]) => {
  'name': 'ACC-SINV-2026-00077',
  'invoice_id_short': '77',
  'customer_name': 'Cafe Branch',
  'customer': 'CUST-B2B',
  'territory': 'Nasr City',
  'status': 'Ready',
  'posting_date': '2026-12-10',
  'grand_total': 900,
  'net_total': 900,
  'total_taxes_and_charges': 0,
  'full_address': '1 Abbas El Akkad, Nasr City',
  'items': const [],
  'requires_acceptance': false,
  ...extra,
};

Future<void> _pumpCard(WidgetTester tester, InvoiceCard invoice) async {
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
        customerAddressRepositoryProvider.overrideWithValue(
          _FakeAddressRepository(),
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
}

void main() {
  group('InvoiceCard from_factory', () {
    test('parses the explicit flag and the warehouse', () {
      final card = InvoiceCard.fromJson(
        _cardJson({
          'from_factory': true,
          'custom_fulfilment_warehouse': 'Finished Goods - J',
        }),
      );
      expect(card.fromFactory, isTrue);
      expect(card.fromFactoryFlag, isTrue);
      expect(card.customFulfilmentWarehouse, 'Finished Goods - J');
    });

    test('accepts 0/1 and falls back to the warehouse', () {
      expect(InvoiceCard.fromJson(_cardJson({'from_factory': 1})).fromFactory,
          isTrue);
      expect(
        InvoiceCard.fromJson(_cardJson({'from_factory': 0})).fromFactoryFlag,
        isFalse,
      );
      expect(
        InvoiceCard.fromJson(
          _cardJson({'custom_fulfilment_warehouse': 'Finished Goods - J'}),
        ).fromFactory,
        isTrue,
      );
      expect(
        InvoiceCard.fromJson(
          _cardJson({'custom_fulfilment_warehouse': null}),
        ).fromFactoryFlag,
        isFalse,
      );
    });

    test('an older payload stays unknown, not false', () {
      final card = InvoiceCard.fromJson(_cardJson());
      expect(card.fromFactoryFlag, isNull);
      expect(card.fromFactory, isFalse);
      expect(card.toJson().containsKey('from_factory'), isFalse);
    });

    test('survives toJson (the amendment launch payload)', () {
      final card = InvoiceCard.fromJson(
        _cardJson({
          'from_factory': true,
          'custom_fulfilment_warehouse': 'Finished Goods - J',
        }),
      );
      final again = InvoiceCard.fromJson(card.toJson());
      expect(card.toJson()['from_factory'], isTrue);
      expect(again.fromFactory, isTrue);
      expect(again.customFulfilmentWarehouse, 'Finished Goods - J');
    });
  });

  group('From factory chip', () {
    testWidgets('shows on a factory card', (tester) async {
      await _pumpCard(
        tester,
        InvoiceCard.fromJson(_cardJson({'from_factory': true})),
      );
      expect(find.byKey(const ValueKey('from-factory-chip')), findsOneWidget);
      expect(find.text('From factory'), findsOneWidget);
    });

    testWidgets('absent on a branch card', (tester) async {
      await _pumpCard(
        tester,
        InvoiceCard.fromJson(_cardJson({'from_factory': false})),
      );
      expect(find.byKey(const ValueKey('from-factory-chip')), findsNothing);
    });
  });

  group('delivery-income amendment', () {
    test('states the card value, and omits it when unknown', () async {
      final dio = MockDio();
      dio.setResponse(
        '/api/method/jarz_pos.api.manager.submit_invoice_amendment',
        createSuccessResponse(data: {'success': true}),
      );
      final service = KanbanService(dio);

      await service.setDeliveryIncomeAmendment(
        invoice: InvoiceCard.fromJson(_cardJson({'from_factory': true})),
        customDeliveryIncome: 80,
      );
      await service.setDeliveryIncomeAmendment(
        invoice: InvoiceCard.fromJson(_cardJson({'from_factory': false})),
        customDeliveryIncome: 80,
      );
      await service.setDeliveryIncomeAmendment(
        invoice: InvoiceCard.fromJson(_cardJson()),
        customDeliveryIncome: 80,
      );

      final payloads = [
        for (final request in dio.requestLog) request['data'] as Map,
      ];
      expect(payloads[0]['fulfil_from_factory'], 1);
      expect(payloads[1]['fulfil_from_factory'], 0);
      expect(payloads[2].containsKey('fulfil_from_factory'), isFalse);
    });
  });

  group('Out For Delivery shortage on a factory order', () {
    final shortPreview = <String, dynamic>{
      'success': true,
      'requires_shortage_reason': true,
      'preview': {
        'approvable_shortages': [
          {
            'item_code': 'JAR-TIRAMISU',
            'item_name': 'Tiramisu jar',
            'available_qty': 2,
            'required_qty': 12,
          },
        ],
      },
    };

    test('skips the branch dialog for a factory card', () {
      expect(
        ofdPreviewOutcome(shortPreview, fromFactory: true),
        OfdPreviewOutcome.factoryShort,
      );
      expect(
        ofdPreviewOutcome(shortPreview, fromFactory: false),
        OfdPreviewOutcome.askBranch,
      );
      expect(
        ofdPreviewOutcome(const {'success': true}, fromFactory: true),
        OfdPreviewOutcome.clear,
      );
    });

    test('names the short item with factory and needed quantities', () {
      final message = ofdFactoryShortageMessage(
        AppLocalizationsEn(),
        shortPreview,
      );
      expect(message, contains("The factory store is short"));
      expect(message, contains('Tiramisu jar: at the factory 2, needed 12'));
    });
  });
}
