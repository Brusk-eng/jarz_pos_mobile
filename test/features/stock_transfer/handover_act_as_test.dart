import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/network/dio_provider.dart';
import 'package:jarz_pos/src/features/stock_transfer/data/stock_handover_models.dart';
import 'package:jarz_pos/src/features/stock_transfer/data/stock_transfer_service.dart';
import 'package:jarz_pos/src/features/stock_transfer/presentation/widgets/handover_act_as.dart';
import 'package:jarz_pos/src/features/stock_transfer/presentation/widgets/stock_handover_card.dart';
import 'package:jarz_pos/src/features/stock_transfer/state/handover_badge.dart';
import 'package:jarz_pos/src/features/stock_transfer/state/stock_handover_providers.dart';

import '../../helpers/mock_services.dart';

const _getContext = '/api/method/jarz_pos.api.stock_handover.get_context';
const _list = '/api/method/jarz_pos.api.stock_handover.list_handovers';
const _respond = '/api/method/jarz_pos.api.stock_handover.respond';
const _listItems = '/api/method/jarz_pos.api.stock_handover.list_items';

const _dokki = HandoverSwitchOption(
  key: 'Dokki - J',
  label: 'Dokki',
  kind: 'branch',
);

Map<String, dynamic> _testerContext({Map<String, dynamic>? actingAs}) => {
      'my_sides': [
        {'warehouse': 'Dokki - J', 'label': 'Dokki', 'kind': 'branch'},
      ],
      'counterparts': [
        {'warehouse': 'Factory - J', 'label': 'Factory', 'kind': 'factory'},
        {'warehouse': 'Dokki - J', 'label': 'Dokki', 'kind': 'branch'},
      ],
      'can_manage': false,
      'can_switch_side': true,
      'acting_as': actingAs,
      'switch_options': [
        {'key': 'manager', 'label': 'Manager', 'kind': 'manager'},
        {'key': 'Factory - J', 'label': 'Factory', 'kind': 'factory'},
        {'key': 'Dokki - J', 'label': 'Dokki', 'kind': 'branch'},
      ],
    };

void main() {
  group('HandoverContext side-switch fields', () {
    test('should parse can_switch_side, acting_as and switch_options', () {
      final ctx = HandoverContext.fromJson(_testerContext(
        actingAs: {'key': 'Dokki - J', 'label': 'Dokki', 'kind': 'branch'},
      ));

      expect(ctx.canSwitchSide, isTrue);
      expect(ctx.actingAs?.key, 'Dokki - J');
      expect(ctx.actingAs?.label, 'Dokki');
      expect(ctx.isSwitched, isTrue);
      expect(ctx.switchOptions.map((o) => o.kind),
          ['manager', 'factory', 'branch']);
      expect(ctx.sideKinds['Factory - J'], 'factory');
    });

    test('should default to no switch when the server predates the fields', () {
      final ctx = HandoverContext.fromJson({'my_sides': [], 'can_manage': 1});

      expect(ctx.canSwitchSide, isFalse);
      expect(ctx.actingAs, isNull);
      expect(ctx.isSwitched, isFalse);
      expect(ctx.switchOptions, isEmpty);
    });

    test('should skip malformed switch options and a null acting_as', () {
      final ctx = HandoverContext.fromJson({
        'can_switch_side': true,
        'acting_as': null,
        'switch_options': [
          {'label': 'no key'},
          'junk',
          {'key': 'Factory - J', 'kind': 'factory'},
        ],
      });

      expect(ctx.actingAs, isNull);
      expect(ctx.switchOptions, hasLength(1));
      expect(ctx.switchOptions.single.label, 'Factory - J');
    });
  });

  group('StockHandover one-side fields', () {
    Map<String, dynamic> row({Object? onShift, Object? testActions}) => {
          'name': 'HND-1',
          'status': 'Pending',
          'from_warehouse': 'Factory - J',
          'to_warehouse': 'Dokki - J',
          'awaiting_side': 'To',
          'awaiting_label': 'Dokki',
          if (onShift != null) 'awaiting_on_shift': onShift,
          if (testActions != null) 'test_actions': testActions,
        };

    test('should parse awaiting_on_shift and test_actions', () {
      final h = StockHandover.fromJson(row(
        onShift: ['Hassan Ali', 'Reem'],
        testActions: [
          {
            'user_name': 'Kareem',
            'side_label': 'Dokki',
            'action': 'confirm',
            'at': '2026-12-02 10:15:00',
          },
        ],
      ));

      expect(h.awaitingOnShift, ['Hassan Ali', 'Reem']);
      expect(h.testActions.single.userName, 'Kareem');
      expect(h.testActions.single.sideLabel, 'Dokki');
      expect(h.testActions.single.action, 'confirm');
      expect(h.testActions.single.at, isNotNull);
    });

    test('should keep awaiting_on_shift null when the server omits it', () {
      final h = StockHandover.fromJson(row());

      expect(h.awaitingOnShift, isNull);
      expect(h.testActions, isEmpty);
    });

    test('should tell a branch-awaited row from a factory-awaited one', () {
      final toBranch = StockHandover.fromJson(row());
      final toFactory = StockHandover.fromJson({
        ...row(),
        'awaiting_side': 'From',
      });
      const kinds = {'Factory - J': 'factory', 'Dokki - J': 'branch'};

      expect(toBranch.awaitsBranch(sideKinds: kinds), isTrue);
      expect(toFactory.awaitsBranch(sideKinds: kinds), isFalse);
    });
  });

  group('StockTransferService act_as', () {
    late MockDio dio;

    setUp(() => dio = MockDio());

    test('should send act_as and drop pos_profile while switched', () async {
      dio.setResponse(_respond, {'message': {'ok': true}});
      final service = StockTransferService(dio, actAs: 'Dokki - J');

      await service.respondToHandover(
        name: 'HND-1',
        action: 'confirm',
        posProfile: 'Zamalek',
      );

      final data = dio.requestLog.last['data'] as Map;
      expect(data['act_as'], 'Dokki - J');
      expect(data.containsKey('pos_profile'), isFalse);
    });

    test('should send nothing new for manager (no switch)', () async {
      dio.setResponse(_list, {'message': {}});
      final service = StockTransferService(dio, actAs: 'manager');

      await service.listHandovers(posProfile: 'Zamalek');

      final data = dio.requestLog.last['data'] as Map;
      expect(data.containsKey('act_as'), isFalse);
      expect(data['pos_profile'], 'Zamalek');
    });

    test('should let a per-call actAs override the service default', () async {
      dio.setResponse(_listItems, {'message': {'items': []}});
      final service = StockTransferService(dio, actAs: 'Dokki - J');

      await service.listHandoverItems(
        myWarehouse: 'Factory - J',
        actAs: 'Factory - J',
      );

      expect((dio.requestLog.last['data'] as Map)['act_as'], 'Factory - J');
    });
  });

  group('handoverActAsProvider', () {
    test('should default to manager and reach the service and context call',
        () async {
      final dio = MockDio()
        ..setResponse(_getContext, {'message': _testerContext()});
      final container = ProviderContainer(overrides: [
        dioProvider.overrideWithValue(dio),
        handoverSelectedProfileProvider.overrideWithValue('Zamalek'),
      ]);
      addTearDown(container.dispose);

      expect(container.read(handoverActAsProvider).isSwitched, isFalse);
      expect(container.read(stockTransferServiceProvider).actAs, 'manager');

      container.read(handoverActAsProvider.notifier).select(_dokki);
      await container.read(stockHandoverContextProvider.future);

      expect(container.read(stockTransferServiceProvider).actAs, 'Dokki - J');
      final data = dio.requestLog.last['data'] as Map;
      expect(data['act_as'], 'Dokki - J');

      container.read(handoverActAsProvider.notifier).reset();
      expect(container.read(handoverActAsKeyProvider), 'manager');
    });
  });

  group('handoverBadgeCount', () {
    test('should leave out Transit receipts under a side switch', () {
      const lists = StockHandoverLists(transitToMatch: 4);

      expect(handoverBadgeCount(lists, includeTransit: false), 0);
      expect(handoverBadgeCount(lists), 4);
    });
  });

  group('Acting as picker and banner', () {
    Future<ProviderContainer> pump(
      WidgetTester tester,
      HandoverContext ctx,
    ) async {
      final container = ProviderContainer(overrides: [
        stockHandoverContextProvider.overrideWith((ref) async => ctx),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            appBar: AppBar(actions: const [HandoverActAsPicker()]),
            body: const Column(children: [HandoverTestModeBanner()]),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('should hide the picker without can_switch_side',
        (tester) async {
      await pump(tester, const HandoverContext(canManage: true));

      expect(find.byKey(const ValueKey('handover-act-as-picker')),
          findsNothing);
      expect(find.byKey(const ValueKey('handover-test-mode-banner')),
          findsNothing);
    });

    testWidgets('should show the picker for a tester and a banner when switched',
        (tester) async {
      final container =
          await pump(tester, HandoverContext.fromJson(_testerContext()));

      expect(find.byKey(const ValueKey('handover-act-as-picker')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('handover-test-mode-banner')),
          findsNothing);

      await tester.tap(find.byKey(const ValueKey('handover-act-as-picker')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dokki').last);
      await tester.pumpAndSettle();

      expect(container.read(handoverActAsProvider).key, 'Dokki - J');
      expect(find.text('Test mode: acting as Dokki'), findsOneWidget);
    });
  });

  group('StockHandoverCard one-side lines', () {
    Future<void> pump(WidgetTester tester, StockHandover h) {
      return tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: StockHandoverCard(
              handover: h,
              sideKinds: const {
                'Factory - J': 'factory',
                'Dokki - J': 'branch',
              },
            ),
          ),
        ),
      ));
    }

    Map<String, dynamic> base() => {
          'name': 'HND-1',
          'status': 'Pending',
          'from_warehouse': 'Factory - J',
          'from_label': 'Factory',
          'to_warehouse': 'Dokki - J',
          'to_label': 'Dokki',
          'awaiting_side': 'To',
          'awaiting_label': 'Dokki',
          'can_respond': false,
        };

    testWidgets('should list who is on shift at the awaited branch',
        (tester) async {
      await pump(
        tester,
        StockHandover.fromJson({
          ...base(),
          'awaiting_on_shift': ['Hassan', 'Reem'],
        }),
      );

      expect(find.text('Hassan, Reem on shift'), findsOneWidget);
    });

    testWidgets('should say no one is on shift', (tester) async {
      await pump(
        tester,
        StockHandover.fromJson({...base(), 'awaiting_on_shift': []}),
      );

      expect(find.text('No one on shift'), findsOneWidget);
    });

    testWidgets('should say nothing when the server omits the field',
        (tester) async {
      await pump(tester, StockHandover.fromJson(base()));

      expect(find.textContaining('on shift'), findsNothing);
    });

    testWidgets('should show one chip per test action', (tester) async {
      await pump(
        tester,
        StockHandover.fromJson({
          ...base(),
          'test_actions': [
            {'user_name': 'Kareem', 'side_label': 'Factory', 'action': 'declare'},
            {'user_name': 'Kareem', 'side_label': 'Dokki', 'action': 'change'},
          ],
        }),
      );

      expect(find.text('Kareem, acting as Factory'), findsOneWidget);
      expect(find.text('Kareem, acting as Dokki'), findsOneWidget);
    });
  });
}
