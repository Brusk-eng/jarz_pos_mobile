// "Add as payment receipt" sheet, with a fake repository.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/chat_inbox/data/chat_repository.dart';
import 'package:jarz_pos/src/features/chat_inbox/data/models/chat_models.dart';
import 'package:jarz_pos/src/features/chat_inbox/data/models/chat_order_ref_models.dart';
import 'package:jarz_pos/src/features/chat_inbox/presentation/widgets/chat_receipt_sheet.dart';

class _FakeRepo extends ChatRepository {
  _FakeRepo({this.failWith}) : super(Dio());

  final Object? failWith;
  final calls = <Map<String, dynamic>>[];

  @override
  Future<List<ChatReceiptTarget>> fetchReceiptTargets(String c) async => const [
        ChatReceiptTarget(
          salesInvoice: 'SINV-3',
          orderNumber: '3003',
          hasReceipt: true,
          receiptStatus: 'Confirmed',
          docstatus: 1,
        ),
        ChatReceiptTarget(
            salesInvoice: 'SINV-2', orderNumber: '2002', docstatus: 1),
        ChatReceiptTarget(
            salesInvoice: 'SINV-1', orderNumber: '1001', docstatus: 1),
      ];

  @override
  Future<ChatResolvedOrder> resolveOrderRef(String ref,
          {String conversation = ''}) async =>
      ref == '9999'
          ? const ChatResolvedOrder(
              found: true,
              salesInvoice: 'SINV-9',
              orderNumber: '9999',
              belongsToChatCustomer: false)
          : const ChatResolvedOrder(found: false);

  @override
  Future<ChatAttachedReceipt> attachReceiptFromChat({
    required String message,
    required String salesInvoice,
    required String paymentMethod,
    double? amount,
  }) async {
    calls.add({
      'message': message,
      'invoice': salesInvoice,
      'method': paymentMethod,
      'amount': amount,
    });
    if (failWith != null) throw failWith!;
    return ChatAttachedReceipt(salesInvoice: salesInvoice);
  }
}

Widget _app(_FakeRepo repo, {Locale locale = const Locale('en')}) {
  return ProviderScope(
    overrides: [chatRepositoryProvider.overrideWithValue(repo)],
    child: MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            key: const ValueKey('open'),
            onPressed: () => showChatReceiptSheet(
              context,
              conversation: 'CHAT-1',
              message: const ChatMessage(
                  name: 'MSG-1', messageType: 'image', mediaUrl: '/private/files/a.jpg'),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('preselects the newest order without a receipt', () {
    final rows = [
      const ChatReceiptTarget(salesInvoice: 'A', hasReceipt: true),
      const ChatReceiptTarget(salesInvoice: 'B'),
      const ChatReceiptTarget(salesInvoice: 'C'),
    ];
    expect(chatPreselectReceiptTarget(rows)!.salesInvoice, 'B');
    expect(chatPreselectReceiptTarget(const []), isNull);
  });

  testWidgets('confirm sends the preselected order, InstaPay, blank amount',
      (tester) async {
    final repo = _FakeRepo();
    await tester.pumpWidget(_app(repo));
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('chat-receipt-confirm')));
    await tester.pumpAndSettle();

    expect(repo.calls, [
      {'message': 'MSG-1', 'invoice': 'SINV-2', 'method': 'InstaPay', 'amount': null},
    ]);
    expect(find.byKey(const ValueKey('chat-receipt-added-snack')), findsOneWidget);
    expect(find.text('Receipt added to order #2002'), findsOneWidget);
  });

  testWidgets('wallet, amount and a typed order number', (tester) async {
    final repo = _FakeRepo();
    await tester.pumpWidget(_app(repo));
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('chat-receipt-method-Wallet')));
    await tester.enterText(find.byKey(const ValueKey('chat-receipt-amount')), '450.5');
    await tester.enterText(find.byKey(const ValueKey('chat-receipt-manual')), '٩٩٩٩');
    await tester.tap(find.byKey(const ValueKey('chat-receipt-find')));
    await tester.pumpAndSettle();
    expect(find.text('Careful: this order belongs to another customer'),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-receipt-confirm')));
    await tester.pumpAndSettle();

    expect(repo.calls.single, {
      'message': 'MSG-1',
      'invoice': 'SINV-9',
      'method': 'Wallet',
      'amount': 450.5,
    });
  });

  testWidgets('unknown typed number says so', (tester) async {
    await tester.pumpWidget(_app(_FakeRepo()));
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('chat-receipt-manual')), '1');
    await tester.tap(find.byKey(const ValueKey('chat-receipt-find')));
    await tester.pumpAndSettle();
    expect(find.text('No order #1 found'), findsOneWidget);
  });

  testWidgets('backend error stays readable in Arabic UI', (tester) async {
    final err = DioException(
      requestOptions: RequestOptions(path: '/x'),
      response: Response(
        requestOptions: RequestOptions(path: '/x'),
        statusCode: 417,
        data: {
          '_server_messages':
              '["{\\"message\\": \\"Receipt already confirmed for this order\\"}"]',
        },
      ),
    );
    final repo = _FakeRepo(failWith: err);
    await tester.pumpWidget(_app(repo, locale: const Locale('ar')));
    await tester.tap(find.byKey(const ValueKey('open')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-receipt-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Receipt already confirmed for this order'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-receipt-sheet')), findsOneWidget);
  });

  test('chatCanAddReceipt only for inbound session photos', () {
    expect(
        chatCanAddReceipt(const ChatMessage(
            name: 'M', messageType: 'image', mediaUrl: '/private/files/a.jpg')),
        isTrue);
    expect(
        chatCanAddReceipt(const ChatMessage(
            name: 'M', direction: 'Outbound', messageType: 'image', mediaUrl: '/private/files/a.jpg')),
        isFalse);
    expect(chatCanAddReceipt(const ChatMessage(name: 'M', messageType: 'text')), isFalse);
  });
}
