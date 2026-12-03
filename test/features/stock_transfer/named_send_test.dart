import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/stock_transfer/data/stock_handover_models.dart';
import 'package:jarz_pos/src/features/stock_transfer/data/stock_transfer_service.dart';
import 'package:jarz_pos/src/features/stock_transfer/presentation/stock_handover_editor_screen.dart';
import 'package:jarz_pos/src/features/stock_transfer/presentation/widgets/stock_handover_card.dart';
import 'package:jarz_pos/src/features/stock_transfer/presentation/widgets/stock_handover_view.dart';
import 'package:jarz_pos/src/features/stock_transfer/state/stock_handover_providers.dart';

import '../../helpers/mock_services.dart';

const _declare = '/api/method/jarz_pos.api.stock_handover.declare';
const _decline = '/api/method/jarz_pos.api.stock_handover.decline_named_send';

const _nasr = HandoverSide(
  warehouse: 'Nasr - J',
  label: 'Nasr City',
  kind: 'branch',
  posProfile: 'Nasr POS',
);
const _dokki = HandoverSide(
  warehouse: 'Dokki - J',
  label: 'Dokki',
  kind: 'branch',
  posProfile: 'Dokki POS',
);
const _factory = HandoverSide(
  warehouse: 'Factory - J',
  label: 'Factory',
  kind: 'factory',
);

const _items = [
  HandoverItemOption(
    itemCode: 'JAR-1',
    itemName: 'Oreo Jar',
    itemGroup: 'Jars',
    stockUom: 'Nos',
  ),
  HandoverItemOption(
    itemCode: 'JAR-2',
    itemName: 'Mango Jar',
    itemGroup: 'Jars',
    stockUom: 'Nos',
  ),
];

Map<String, dynamic> _namedSend({
  bool incoming = true,
  bool canConfirm = true,
  bool canDecline = true,
}) => {
  'name': 'HO-1',
  'status': 'Pending',
  'kind': 'Dispatch',
  'from_warehouse': 'Nasr - J',
  'from_label': 'Nasr City',
  'to_warehouse': '',
  'awaiting_side': 'Manager',
  'intended_to': 'Dokki - J',
  'intended_to_label': 'Dokki',
  'incoming_named_send': incoming,
  'can_confirm_named': canConfirm,
  'can_decline_named': canDecline,
  'items': [
    {'item_code': 'JAR-1', 'item_name': 'Oreo Jar', 'qty': 10, 'remaining_qty': 6},
    {'item_code': 'JAR-2', 'item_name': 'Mango Jar', 'qty': 4},
  ],
};

Widget _app({
  required MockDio dio,
  required Widget home,
  Locale locale = const Locale('en'),
  List<Override> extra = const [],
}) {
  return ProviderScope(
    overrides: [
      stockTransferServiceProvider.overrideWithValue(StockTransferService(dio)),
      stockHandoverItemsProvider.overrideWith((ref, q) async => _items),
      ...extra,
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

/// A home page with a button that pushes [editor], like the real list does.
Widget _launcher(Widget Function() editor) => Builder(
  builder: (context) => Scaffold(
    body: Center(
      child: ElevatedButton(
        onPressed: () => Navigator.of(
          context,
        ).push<bool>(MaterialPageRoute(builder: (_) => editor())),
        child: const Text('open'),
      ),
    ),
  ),
);

Future<void> _openAndFill(WidgetTester tester, {String qty = '3'}) async {
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  final field = find.descendant(
    of: find.byKey(const ValueKey('JAR-1')),
    matching: find.byType(TextField),
  );
  await tester.enterText(field.first, qty);
  await tester.pump();
  await tester.tap(find.byIcon(Icons.fact_check_outlined));
  await tester.pumpAndSettle();
}

Finder get _sendButton => find.widgetWithText(FilledButton, 'Confirm and send');

void main() {
  group('parsing', () {
    test('should default every named-send field when the server lacks them', () {
      final h = StockHandover.fromJson({
        'name': 'HO-9',
        'status': 'Pending',
        'kind': 'Dispatch',
        'items': [
          {'item_code': 'A', 'qty': 5},
        ],
      });
      expect(h.intendedTo, '');
      expect(h.hasIntendedTo, isFalse);
      expect(h.incomingNamedSend, isFalse);
      expect(h.canConfirmNamed, isFalse);
      expect(h.canDeclineNamed, isFalse);
      expect(h.items.first.remainingQty, isNull);
      expect(h.items.first.remainingOrQty, 5);
    });

    test('should parse the named-send fields and remaining qty', () {
      final h = StockHandover.fromJson(_namedSend());
      expect(h.intendedTo, 'Dokki - J');
      expect(h.intendedToLabel, 'Dokki');
      expect(h.incomingNamedSend, isTrue);
      expect(h.canConfirmNamed, isTrue);
      expect(h.canDeclineNamed, isTrue);
      expect(h.items[0].remainingOrQty, 6);
      expect(h.items[1].remainingOrQty, 4);
    });

    test('should parse intended_to on a transit send', () {
      final s = TransitSend.fromJson({
        'name': 'HO-1',
        'source_warehouse': 'Nasr - J',
        'intended_to': 'Dokki - J',
        'intended_to_label': 'Dokki',
      });
      expect(s.intendedToLabel, 'Dokki');
      expect(TransitSend.fromJson({'name': 'x'}).intendedTo, '');
    });
  });

  group('service request bodies', () {
    late MockDio dio;
    late StockTransferService service;

    setUp(() {
      dio = MockDio();
      service = StockTransferService(dio, actAs: 'Nasr - J');
    });

    test('should send the named destination as counterpart_warehouse', () async {
      dio.setResponse(_declare, {'message': {'ok': true}});
      await service.declareHandover(
        myWarehouse: 'Nasr - J',
        counterpartWarehouse: 'Dokki - J',
        direction: 'out',
        lines: [
          {'item_code': 'JAR-1', 'qty': 3},
        ],
        posProfile: 'Nasr POS',
      );
      final data = dio.requestLog.last['data'] as Map;
      expect(data['counterpart_warehouse'], 'Dokki - J');
      expect(data['direction'], 'out');
      expect(data.containsKey('answers_send'), isFalse);
      expect(data['act_as'], 'Nasr - J');
    });

    test('should send no destination for "I don\'t know"', () async {
      dio.setResponse(_declare, {'message': {'ok': true}});
      await service.declareHandover(
        myWarehouse: 'Nasr - J',
        counterpartWarehouse: '',
        direction: 'out',
        lines: [
          {'item_code': 'JAR-1', 'qty': 3},
        ],
      );
      final data = dio.requestLog.last['data'] as Map;
      expect(data.containsKey('counterpart_warehouse'), isFalse);
    });

    test('should send answers_send and read auto_matched', () async {
      dio.setResponse(_declare, {
        'message': {'ok': true, 'auto_matched': true},
      });
      final outcome = await service.declareHandoverOutcome(
        myWarehouse: 'Dokki - J',
        counterpartWarehouse: 'Nasr - J',
        direction: 'in',
        lines: [
          {'item_code': 'JAR-1', 'qty': 6},
        ],
        answersSend: 'HO-1',
      );
      final data = dio.requestLog.last['data'] as Map;
      expect(data['answers_send'], 'HO-1');
      expect(data['counterpart_warehouse'], 'Nasr - J');
      expect(outcome.autoMatched, isTrue);
    });

    test('should treat a missing auto_matched as false', () async {
      dio.setResponse(_declare, {'message': {'ok': true}});
      final outcome = await service.declareHandoverOutcome(
        myWarehouse: 'Dokki - J',
        direction: 'in',
        lines: [
          {'item_code': 'JAR-1', 'qty': 6},
        ],
      );
      expect(outcome.autoMatched, isFalse);
    });

    test('should call decline_named_send with name, reason and scope', () async {
      dio.setResponse(_decline, {'message': {'ok': true}});
      await service.declineNamedSend(
        name: 'HO-1',
        reason: ' wrong branch ',
        posProfile: 'Dokki POS',
        actAs: 'manager',
      );
      final last = dio.requestLog.last;
      expect(last['path'], _decline);
      final data = last['data'] as Map;
      expect(data['name'], 'HO-1');
      expect(data['reason'], 'wrong branch');
      expect(data['pos_profile'], 'Dokki POS');
      expect(data.containsKey('act_as'), isFalse);
    });
  });

  group('"I sent out" destination chips', () {
    late MockDio dio;

    setUp(() {
      dio = MockDio()..setResponse(_declare, {'message': {'ok': true}});
    });

    Widget editor({Locale locale = const Locale('en')}) => _app(
      dio: dio,
      locale: locale,
      home: _launcher(
        () => StockHandoverEditorScreen.declare(
          mode: HandoverEditMode.sentOut,
          mySide: _nasr,
          destinations: const [_nasr, _factory, _dokki],
        ),
      ),
    );

    testWidgets('should list the other sides, never my own, and require a choice',
        (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(editor());
      await _openAndFill(tester);

      expect(
        find.byKey(const ValueKey('handover-destination-Dokki - J')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('handover-destination-Factory - J')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('handover-destination-Nasr - J')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('handover-destination-unknown')),
        findsOneWidget,
      );
      // Nothing preselected: Send stays disabled until one is tapped.
      expect(tester.widget<FilledButton>(_sendButton).onPressed, isNull);
      expect(dio.requestLog, isEmpty);
    });

    testWidgets('should send a blank destination for "I don\'t know"',
        (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(editor());
      await _openAndFill(tester);

      await tester.tap(
        find.byKey(const ValueKey('handover-destination-unknown')),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(_sendButton).onPressed, isNotNull);
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      final data = dio.requestLog.last['data'] as Map;
      expect(data.containsKey('counterpart_warehouse'), isFalse);
      expect(data['direction'], 'out');
      expect(find.text('Sent out. The stock is now In Transit.'), findsOneWidget);
    });

    testWidgets('should send the named branch and say who confirms it',
        (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(editor());
      await _openAndFill(tester);

      await tester.tap(
        find.byKey(const ValueKey('handover-destination-Dokki - J')),
      );
      await tester.pumpAndSettle();
      expect(find.text('You sent out to Dokki:'), findsOneWidget);
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      final data = dio.requestLog.last['data'] as Map;
      expect(data['counterpart_warehouse'], 'Dokki - J');
      expect(data['direction'], 'out');
      expect(data['my_warehouse'], 'Nasr - J');
      expect(
        find.text('Sent to Dokki — Dokki confirms it'),
        findsOneWidget,
      );
    });

    testWidgets('should not overflow in Arabic on a 360dp phone',
        (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(editor(locale: const Locale('ar')));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byKey(const ValueKey('JAR-1')),
        matching: find.byType(TextField),
      );
      await tester.enterText(field.first, '3');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.fact_check_outlined));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('handover-destination-unknown')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('incoming named send', () {
    Future<void> pumpCard(
      WidgetTester tester,
      StockHandover h, {
      VoidCallback? onConfirm,
      VoidCallback? onDecline,
    }) {
      return tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: StockHandoverCard(
                handover: h,
                onConfirmNamed: onConfirm,
                onDeclineNamed: onDecline,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('should show "<sender> sent you", remaining qty and both actions',
        (tester) async {
      var confirmed = 0;
      var declined = 0;
      await pumpCard(
        tester,
        StockHandover.fromJson(_namedSend()),
        onConfirm: () => confirmed++,
        onDecline: () => declined++,
      );

      expect(find.text('Nasr City sent you …'), findsOneWidget);
      expect(find.text('6'), findsOneWidget); // remaining, not the 10 sent
      expect(find.text('10'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('handover-confirm-named')));
      await tester.tap(find.byKey(const ValueKey('handover-decline-named')));
      expect(confirmed, 1);
      expect(declined, 1);
    });

    testWidgets('should hide an action the server did not allow',
        (tester) async {
      await pumpCard(
        tester,
        StockHandover.fromJson(_namedSend(canConfirm: false)),
      );
      expect(find.byKey(const ValueKey('handover-confirm-named')), findsNothing);
      expect(
        find.byKey(const ValueKey('handover-decline-named')),
        findsOneWidget,
      );
    });

    testWidgets('should show no named actions on a plain send or old server',
        (tester) async {
      await pumpCard(
        tester,
        StockHandover.fromJson(_namedSend(incoming: false)),
      );
      expect(find.byKey(const ValueKey('handover-confirm-named')), findsNothing);
      expect(find.byKey(const ValueKey('handover-decline-named')), findsNothing);
    });

    testWidgets('should show the intended destination on the sender\'s row',
        (tester) async {
      await pumpCard(
        tester,
        StockHandover.fromJson(_namedSend(incoming: false)),
      );
      expect(find.text('Nasr City → Dokki'), findsOneWidget);
      expect(find.text('Waiting for Dokki'), findsOneWidget);
    });
  });

  group('confirm received (answers_send)', () {
    late MockDio dio;

    setUp(() => dio = MockDio());

    Widget editor() => _app(
      dio: dio,
      home: _launcher(
        () => StockHandoverEditorScreen.declare(
          mode: HandoverEditMode.received,
          mySide: _dokki,
          answerSend: StockHandover.fromJson(_namedSend()),
        ),
      ),
    );

    Future<void> openAndSend(WidgetTester tester) async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.fact_check_outlined));
      await tester.pumpAndSettle();
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();
    }

    testWidgets('should prefill remaining quantities and pass answers_send',
        (tester) async {
      dio.setResponse(_declare, {
        'message': {'ok': true, 'auto_matched': true},
      });
      await tester.pumpWidget(editor());
      await openAndSend(tester);

      final data = dio.requestLog.last['data'] as Map;
      expect(data['answers_send'], 'HO-1');
      expect(data['direction'], 'in');
      expect(data['counterpart_warehouse'], 'Nasr - J');
      expect(data['my_warehouse'], 'Dokki - J');
      expect(data['lines'], [
        {'item_code': 'JAR-1', 'qty': 6.0},
        {'item_code': 'JAR-2', 'qty': 4.0},
      ]);
    });

    testWidgets('should say stock moved when it was auto matched',
        (tester) async {
      dio.setResponse(_declare, {
        'message': {'ok': true, 'auto_matched': true},
      });
      await tester.pumpWidget(editor());
      await openAndSend(tester);
      expect(find.text('Received — stock moved to Dokki'), findsOneWidget);
    });

    testWidgets('should say it waits for a manager when it was not matched',
        (tester) async {
      dio.setResponse(_declare, {'message': {'ok': true, 'auto_matched': false}});
      await tester.pumpWidget(editor());
      await openAndSend(tester);
      expect(find.text('Sent. Waiting for a manager to match.'), findsOneWidget);
      expect(find.textContaining('stock moved to'), findsNothing);
    });
  });

  group('handover list actions', () {
    late MockDio dio;

    setUp(() {
      dio = MockDio()..setResponse(_decline, {'message': {'ok': true}});
    });

    Widget view() => _app(
      dio: dio,
      home: const Scaffold(body: StockHandoverView()),
      extra: [
        handoverSelectedProfileProvider.overrideWithValue('Dokki POS'),
        stockHandoverContextProvider.overrideWith(
          (ref) async => const HandoverContext(
            mySides: [_dokki],
            counterparts: [_nasr, _factory, _dokki],
          ),
        ),
        stockHandoverListsProvider.overrideWith(
          (ref, q) async => StockHandoverLists(
            waitingForMe: [StockHandover.fromJson(_namedSend())],
          ),
        ),
      ],
    );

    testWidgets('Not ours should ask, then call decline_named_send',
        (tester) async {
      await tester.pumpWidget(view());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('handover-decline-named')));
      await tester.pumpAndSettle();
      expect(find.text('Not ours?'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'not for us');
      await tester.tap(find.widgetWithText(FilledButton, 'Not ours'));
      await tester.pumpAndSettle();

      final declineCalls = dio.requestLog.where((r) => r['path'] == _decline);
      expect(declineCalls, hasLength(1));
      final data = declineCalls.single['data'] as Map;
      expect(data['name'], 'HO-1');
      expect(data['reason'], 'not for us');
      expect(data['pos_profile'], 'Dokki POS');
    });

    testWidgets('Cancelling the dialog should not call the endpoint',
        (tester) async {
      await tester.pumpWidget(view());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('handover-decline-named')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();

      expect(dio.requestLog.where((r) => r['path'] == _decline), isEmpty);
    });

    testWidgets('Confirm received should open the received editor prefilled',
        (tester) async {
      await tester.pumpWidget(view());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('handover-confirm-named')));
      await tester.pumpAndSettle();

      // The editor's items step: Oreo Jar prefilled with the remaining 6.
      expect(find.byType(StockHandoverEditorScreen), findsOneWidget);
      final field = find.descendant(
        of: find.byKey(const ValueKey('JAR-1')),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(field.first).controller?.text, '6');
    });
  });
}
