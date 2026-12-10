// Past orders in the chat thread: `get_customer_orders` parsing, the
// repository queries, the past-orders sheet (loading / error / empty / cards,
// expand, Order again), and "Order again" from the thread opening the POS with
// the `get_reorder_prefill` order (no AI).
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/constants/api_endpoints.dart';
import 'package:jarz_pos/src/core/constants/app_routes.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/core/websocket/websocket_service.dart';
import 'package:jarz_pos/src/features/chat_inbox/data/chat_repository.dart';
import 'package:jarz_pos/src/features/chat_inbox/data/models/chat_models.dart';
import 'package:jarz_pos/src/features/chat_inbox/data/models/chat_past_orders.dart';
import 'package:jarz_pos/src/features/chat_inbox/presentation/screens/chat_thread_screen.dart';
import 'package:jarz_pos/src/features/chat_inbox/presentation/widgets/chat_past_orders_sheet.dart';
import 'package:jarz_pos/src/features/chat_inbox/state/chat_providers.dart';

import '../../helpers/mock_services.dart';
import '../../helpers/test_helpers.dart';

const _conv = 'CHAT-1';

Map<String, dynamic> _bundleLine() => {
      'kind': 'bundle',
      'item_code': 'TRIO-BOX',
      'item_name': 'Trio Box',
      'qty': 2,
      'amount': 960.0,
      'bundle_code': 'BNDL-1',
      'free': false,
      'children': [
        {'item_code': 'LOTUS-L', 'item_name': 'Lotus Jar', 'qty': 1},
        {'item_code': 'NUT-L', 'item_name': 'جرة نوتيلا', 'qty': '2'},
      ],
    };

Map<String, dynamic> _orderJson({
  String name = 'ACC-SINV-2026-12345',
  Object? woo = 21001,
  String date = '2026-12-01',
  Object canReorder = true,
  bool pickup = false,
  String? returnStatus,
}) =>
    {
      'name': name,
      'woo_order_id': woo,
      'posting_date': date,
      'posting_time': '18:20:11.123456',
      'state': 'Delivered',
      'status': 'Paid',
      'grand_total': 1280.0,
      'payment_method': 'Cash',
      'is_pickup': pickup,
      'territory': 'Nasr City',
      'address': '12 X St',
      'delivery_date': date,
      'delivery_slot_label': '6 PM - 8 PM',
      'courier': 'Ahmed Ali',
      'courier_phone': '01000000001',
      'return_status': returnStatus,
      'can_reorder': canReorder,
      'lines': [
        _bundleLine(),
        {
          'kind': 'item',
          'item_code': 'NUT-L',
          'item_name': 'Nutella Jar',
          'qty': 2,
          'amount': 320.0,
          'bundle_code': null,
          'free': false,
          'children': <dynamic>[],
        },
        {
          'kind': 'item',
          'item_code': 'SPOON',
          'item_name': 'Gift Spoon',
          'qty': 1,
          'amount': 0,
          'free': true,
        },
      ],
    };

Map<String, dynamic> _ordersEnvelope(List<Map<String, dynamic>> orders,
        {String? customer = 'CUST-1'}) =>
    {
      'message': {'customer': customer, 'orders': orders},
    };

Map<String, dynamic> _threadJson({String? customer = 'CUST-1'}) => {
      'message': {
        'conversation': {
          'name': _conv,
          'channel': 'WhatsApp',
          'status': 'Open',
          'contact_name': 'Mona',
          'last_message_at': '2026-12-10 10:00:00',
          'last_direction': 'Inbound',
          'customer': customer,
          'customer_name': customer == null ? null : 'Mona Ali',
        },
        'messages': <dynamic>[],
        'draft': null,
        'customer': customer == null
            ? null
            : {'name': customer, 'customer_name': 'Mona Ali'},
      },
    };

const _delegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

Widget _sheetApp(
  MockDio dio, {
  required ValueChanged<String> onOrderAgain,
  ChatPhoneCaller? onCall,
  Locale locale = const Locale('en'),
}) =>
    ProviderScope(
      overrides: [
        chatRepositoryProvider.overrideWithValue(ChatRepository(dio)),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: _delegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ChatPastOrdersView(
            conversation: _conv,
            customerName: 'Mona Ali',
            onOrderAgain: onOrderAgain,
            onCall: onCall ?? (_) async => true,
          ),
        ),
      ),
    );

void _view(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPlatformChannels();

  group('ChatCustomerOrders parsing', () {
    test('bundle with children, free line, totals and details', () {
      final page = ChatCustomerOrders.fromJson({
        'customer': 'CUST-1',
        'orders': [_orderJson()],
      });
      expect(page.customer, 'CUST-1');
      final order = page.orders.single;
      expect(order.name, 'ACC-SINV-2026-12345');
      expect(order.wooOrderId, 21001);
      expect(order.displayNumber, '21001');
      expect(order.postedAt, DateTime(2026, 12, 1, 18, 20, 11));
      expect(order.state, 'Delivered');
      expect(order.status, 'Paid');
      expect(order.grandTotal, 1280.0);
      expect(order.paymentMethod, 'Cash');
      expect(order.isPickup, isFalse);
      expect(order.territory, 'Nasr City');
      expect(order.courierPhone, '01000000001');
      expect(order.canReorder, isTrue);
      expect(order.isReturned, isFalse);
      expect(order.lines, hasLength(3));

      final bundle = order.lines[0];
      expect(bundle.isBundle, isTrue);
      expect(bundle.qty, 2);
      expect(bundle.bundleCode, 'BNDL-1');
      expect(bundle.children, hasLength(2));
      expect(bundle.children[1].itemName, 'جرة نوتيلا');
      expect(bundle.children[1].qty, 2);

      final item = order.lines[1];
      expect(item.isBundle, isFalse);
      expect(item.amount, 320.0);
      expect(item.free, isFalse);

      expect(order.lines[2].free, isTrue);
      expect(order.linesSummary, '2× Trio Box, 2× Nutella Jar, Gift Spoon');
    });

    test('missing and oddly-typed fields do not throw', () {
      final page = ChatCustomerOrders.fromJson({
        'customer': null,
        'orders': [
          {
            'name': 'SINV-1',
            'woo_order_id': null,
            'grand_total': '99.5',
            'is_pickup': 1,
            'lines': [
              {'item_code': 'A', 'qty': '1.5'},
              {'children': [{'item_name': 'X'}], 'item_name': 'Box'},
              {'item_code': '', 'item_name': ''}, // nothing: dropped
              'garbage',
            ],
          },
          {'woo_order_id': 5}, // no name: dropped
          'garbage',
        ],
      });
      expect(page.customer, isNull);
      final order = page.orders.single;
      expect(order.wooOrderId, isNull);
      expect(order.displayNumber, 'SINV-1');
      expect(order.postedAt, isNull);
      expect(order.grandTotal, 99.5);
      expect(order.isPickup, isTrue);
      expect(order.canReorder, isTrue, reason: 'absent: the server decides');
      expect(order.state, isNull);
      expect(order.lines, hasLength(2));
      expect(order.lines[0].itemName, 'A', reason: 'name falls back to code');
      expect(order.lines[0].qty, 1.5);
      expect(order.lines[0].isBundle, isFalse);
      expect(order.lines[1].isBundle, isTrue, reason: 'children make a bundle');
      expect(chatQtyLabel(1.5), '1.5');
      expect(chatQtyLabel(2), '2');

      expect(ChatCustomerOrders.fromJson(null).orders, isEmpty);
      expect(ChatCustomerOrders.fromJson({'orders': 'x'}).orders, isEmpty);
    });

    test('orders are newest first; can_reorder false and returns are read',
        () {
      final page = ChatCustomerOrders.fromJson({
        'customer': 'CUST-1',
        'orders': [
          _orderJson(name: 'OLD', date: '2026-10-01'),
          _orderJson(
            name: 'NEW',
            date: '2026-12-05',
            canReorder: 0,
            returnStatus: 'Partially Returned',
          ),
        ],
      });
      expect(page.orders.map((o) => o.name), ['NEW', 'OLD']);
      expect(page.orders.first.canReorder, isFalse);
      expect(page.orders.first.isReturned, isTrue);
    });
  });

  group('ChatRepository', () {
    test('fetchCustomerOrders sends conversation and limit', () async {
      final dio = MockDio()
        ..setResponse(
          ChatRepository.getCustomerOrdersPath,
          _ordersEnvelope([_orderJson()]),
        );
      final page = await ChatRepository(dio).fetchCustomerOrders(_conv);
      expect(dio.requestLog.last['method'], 'GET');
      expect(dio.requestLog.last['queryParameters'],
          {'conversation': _conv, 'limit': 20});
      expect(page.orders.single.wooOrderId, 21001);
    });

    test('fetchReorderPrefill parses the order prefill shape', () async {
      final dio = MockDio()
        ..setResponse(ChatRepository.getReorderPrefillPath, {
          'message': {
            'customer': {'name': 'CUST-1', 'customer_name': 'Mona Ali'},
            'order': {
              'lines': [
                {'kind': 'item', 'item_code': 'NUT-L', 'qty': 2},
              ],
              'notes': 'Repeat of order #21001 (2026-12-01)',
              'warnings': ['"Mango" is paused'],
            },
            'order_error': null,
          },
        });
      final prefill = await ChatRepository(dio)
          .fetchReorderPrefill(_conv, 'ACC-SINV-2026-12345');
      expect(dio.requestLog.last['queryParameters'],
          {'conversation': _conv, 'invoice': 'ACC-SINV-2026-12345'});
      expect(prefill.customer?['name'], 'CUST-1');
      expect(prefill.order!.lines.single.itemCode, 'NUT-L');
      expect(prefill.order!.warnings, ['"Mango" is paused']);
    });
  });

  group('past orders sheet', () {
    testWidgets('renders orders; a card expands to every line and detail',
        (tester) async {
      _view(tester, const Size(800, 1600));
      final dio = MockDio()
        ..setResponse(
          ChatRepository.getCustomerOrdersPath,
          _ordersEnvelope([
            _orderJson(name: 'SINV-A', woo: 21001),
            _orderJson(
              name: 'SINV-B',
              woo: 20900,
              date: '2026-11-20',
              pickup: true,
              returnStatus: 'Returned',
            ),
          ]),
        );
      final called = <String>[];
      final calls = <String>[];
      await tester.pumpWidget(_sheetApp(
        dio,
        onOrderAgain: called.add,
        onCall: (phone) async {
          calls.add(phone);
          return true;
        },
      ));
      expect(find.byKey(const ValueKey('chat-past-orders-loading')),
          findsOneWidget);
      await tester.pumpAndSettle();

      expect(find.text('Past orders (2)'), findsOneWidget);
      expect(find.text('#21001'), findsOneWidget);
      expect(find.text('#20900'), findsOneWidget);
      expect(find.text('1 Dec 2026'), findsOneWidget);
      expect(find.text('Delivered'), findsNWidgets(2));
      expect(find.text('Pickup'), findsOneWidget);
      expect(find.text('Returned'), findsOneWidget);
      // Collapsed: a one-line summary, no line rows yet.
      expect(find.text('Lotus Jar'), findsNothing);
      expect(
        find.byKey(const ValueKey('chat-past-order-details-SINV-A')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('chat-past-order-toggle-SINV-A')));
      await tester.pumpAndSettle();
      final details =
          find.byKey(const ValueKey('chat-past-order-details-SINV-A'));
      expect(details, findsOneWidget);
      Finder inDetails(String text) =>
          find.descendant(of: details, matching: find.text(text));
      expect(inDetails('Trio Box'), findsOneWidget);
      expect(inDetails('Lotus Jar'), findsOneWidget);
      expect(inDetails('جرة نوتيلا'), findsOneWidget);
      expect(inDetails('In each box:'), findsOneWidget);
      expect(inDetails('Nutella Jar'), findsOneWidget);
      expect(inDetails('Free'), findsOneWidget);
      expect(inDetails('×2'), findsNWidgets(3));
      expect(inDetails('12 X St · Nasr City'), findsOneWidget);
      expect(inDetails('Payment: Cash'), findsOneWidget);
      expect(inDetails('Courier: Ahmed Ali'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('chat-past-order-call-SINV-A')));
      await tester.pump();
      expect(calls, ['01000000001']);

      await tester.tap(find.byKey(const ValueKey('chat-order-again-SINV-A')));
      await tester.pump();
      expect(called, ['SINV-A']);
    });

    testWidgets('"Order again" is disabled when the order cannot be repeated',
        (tester) async {
      _view(tester, const Size(800, 1600));
      final dio = MockDio()
        ..setResponse(
          ChatRepository.getCustomerOrdersPath,
          _ordersEnvelope([_orderJson(name: 'SINV-X', canReorder: false)]),
        );
      final called = <String>[];
      await tester.pumpWidget(_sheetApp(dio, onOrderAgain: called.add));
      await tester.pumpAndSettle();

      final button = tester.widget<ButtonStyleButton>(
        find.byKey(const ValueKey('chat-order-again-SINV-X')),
      );
      expect(button.onPressed, isNull);
      expect(find.text('This order cannot be repeated.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chat-order-again-SINV-X')));
      await tester.pump();
      expect(called, isEmpty);
    });

    testWidgets('empty: "No previous orders"', (tester) async {
      final dio = MockDio()
        ..setResponse(
          ChatRepository.getCustomerOrdersPath,
          _ordersEnvelope(const []),
        );
      await tester.pumpWidget(_sheetApp(dio, onOrderAgain: (_) {}));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-past-orders-empty')),
          findsOneWidget);
      expect(find.text('No previous orders'), findsOneWidget);
    });

    testWidgets('error shows a retry that reloads', (tester) async {
      final dio = MockDio()
        ..setError(
          ChatRepository.getCustomerOrdersPath,
          DioException(
            requestOptions:
                RequestOptions(path: ChatRepository.getCustomerOrdersPath),
            type: DioExceptionType.connectionError,
          ),
        );
      await tester.pumpWidget(_sheetApp(dio, onOrderAgain: (_) {}));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-past-orders-error')),
          findsOneWidget);

      dio.setResponse(
        ChatRepository.getCustomerOrdersPath,
        _ordersEnvelope([_orderJson(name: 'SINV-A')]),
      );
      await tester.tap(find.byKey(const ValueKey('chat-past-orders-retry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-past-orders-error')),
          findsNothing);
      expect(find.text('#21001'), findsOneWidget);
    });

    testWidgets('Arabic at 320 px: no overflow, Arabic labels', (tester) async {
      _view(tester, const Size(320, 640));
      final dio = MockDio()
        ..setResponse(
          ChatRepository.getCustomerOrdersPath,
          _ordersEnvelope([
            _orderJson(name: 'SINV-A', pickup: true, returnStatus: 'Returned'),
          ]),
        );
      await tester.pumpWidget(_sheetApp(
        dio,
        onOrderAgain: (_) {},
        locale: const Locale('ar'),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-past-order-toggle-SINV-A')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('اطلب مرة أخرى'), findsOneWidget);
      expect(find.text('مجاني'), findsOneWidget);
      expect(find.text('استلام من الفرع'), findsWidgets);
      expect(find.text('تم التوصيل'), findsOneWidget);
    });
  });

  group('thread screen', () {
    Widget app(MockDio dio, List<Object?> posExtras) {
      final router = GoRouter(
        initialLocation: '/chats/$_conv',
        routes: [
          GoRoute(
            path: '/chats/:name',
            builder: (_, state) =>
                ChatThreadScreen(conversation: state.pathParameters['name']!),
          ),
          GoRoute(
            path: AppRoutes.pos,
            builder: (_, state) {
              posExtras.add(state.extra);
              return const Scaffold(body: Text('POS'));
            },
          ),
        ],
      );
      return ProviderScope(
        overrides: [
          chatRepositoryProvider.overrideWithValue(ChatRepository(dio)),
          userRolesFutureProvider.overrideWith(
            (ref) async => UserRoles(
              user: 'mod@jarz.test',
              fullName: 'Mod',
              roles: const ['Moderator'],
              requirePosShift: false,
              canAccessB2b: false,
              isB2bSalesRep: false,
            ),
          ),
          webSocketServiceProvider.overrideWithValue(MockWebSocketService()),
          chatUnreadTotalProvider
              .overrideWith((ref) async => ChatUnreadTotal.zero),
        ],
        child: MaterialApp.router(
          locale: const Locale('en'),
          localizationsDelegates: _delegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      );
    }

    testWidgets('no linked customer: no Past orders button', (tester) async {
      _view(tester, const Size(800, 1600));
      final dio = MockDio()
        ..setResponse(
          ApiEndpoints.chatGetConversation,
          _threadJson(customer: null),
        );
      await tester.pumpWidget(app(dio, []));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-start-order')), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-past-orders')), findsNothing);
    });

    testWidgets('Past orders → Order again opens the POS with the copied order',
        (tester) async {
      _view(tester, const Size(800, 1600));
      final dio = MockDio()
        ..setResponse(ApiEndpoints.chatGetConversation, _threadJson())
        ..setResponse(
          ChatRepository.getCustomerOrdersPath,
          _ordersEnvelope([_orderJson(name: 'SINV-A')]),
        )
        ..setResponse(ChatRepository.getReorderPrefillPath, {
          'message': {
            'customer': {'name': 'CUST-1', 'customer_name': 'Mona Ali'},
            'order': {
              'lines': [
                {'kind': 'item', 'item_code': 'NUT-L', 'qty': 2},
              ],
              'notes': 'Repeat of order #21001 (2026-12-01)',
              'warnings': <dynamic>[],
            },
            'order_error': null,
          },
        });
      final extras = <Object?>[];
      await tester.pumpWidget(app(dio, extras));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('chat-past-orders')));
      await tester.pumpAndSettle();
      expect(find.text('#21001'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('chat-order-again-SINV-A')));
      await tester.pumpAndSettle();

      final reorder = dio.requestLog
          .where((r) => r['path'] == ChatRepository.getReorderPrefillPath)
          .toList();
      expect(reorder, hasLength(1));
      expect(reorder.single['queryParameters'],
          {'conversation': _conv, 'invoice': 'SINV-A'});
      // No AI read: get_order_prefill is never called.
      expect(
        dio.requestLog.where(
            (r) => r['path'] == ApiEndpoints.chatGetOrderPrefill),
        isEmpty,
      );
      expect(find.text('POS'), findsOneWidget);
      final extra = extras.last as Map<String, dynamic>;
      expect(extra['mode'], 'chat_order');
      expect(extra['conversation'], _conv);
      expect((extra['customer'] as Map)['name'], 'CUST-1');
      final order = ChatPrefillOrder.fromJson(extra['chat_order']);
      expect(order.lines.single.itemCode, 'NUT-L');
      expect(order.notes, startsWith('Repeat of order #21001'));
    });

    testWidgets('menu and customer card both open Past orders', (tester) async {
      _view(tester, const Size(800, 1600));
      final dio = MockDio()
        ..setResponse(ApiEndpoints.chatGetConversation, _threadJson())
        ..setResponse(
          ChatRepository.getCustomerOrdersPath,
          _ordersEnvelope(const []),
        );
      await tester.pumpWidget(app(dio, []));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('chat-thread-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-menu-past-orders')));
      await tester.pumpAndSettle();
      expect(find.text('No previous orders'), findsOneWidget);
      Navigator.of(tester.element(find.text('No previous orders'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('chat-thread-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Customer card'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-customer-past-orders')));
      await tester.pumpAndSettle();
      expect(find.text('No previous orders'), findsOneWidget);
    });
  });
}
