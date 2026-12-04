import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/presentation/assistant_screen.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/expense_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/purchase_request_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/stock_transfer_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/supplier_payment_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';
import 'package:jarz_pos/src/features/expenses/models/expense_models.dart';
import 'package:jarz_pos/src/features/purchase/data/purchase_service.dart';

class _FakePurchaseService extends PurchaseService {
  _FakePurchaseService() : super(Dio());

  @override
  Future<Map<String, dynamic>> getItemDetails(String itemCode) async => {
        'item_code': itemCode,
        'stock_uom': 'Kg',
        'uoms': [
          {'uom': 'Kg', 'conversion_factor': 1},
          {'uom': 'Sack', 'conversion_factor': 50},
        ],
      };
}

Widget _host(Widget child, {String locale = 'en', List<Override> extra = const []}) {
  return ProviderScope(
    overrides: [
      purchaseServiceProvider.overrideWithValue(_FakePurchaseService()),
      assistantExpenseOptionsProvider.overrideWith(
        (ref) async => ExpenseBootstrap.fromJson({
          'is_manager': true,
          'reasons': [
            {'account': 'Transport - J', 'label': 'Transport'},
          ],
          'payment_sources': const [],
        }),
      ),
      ...extra,
    ],
    child: MaterialApp(
      locale: Locale(locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: child,
        ),
      ),
    ),
  );
}

void _bigScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2800);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

void main() {
  for (final locale in ['en', 'ar']) {
    testWidgets('purchase request card renders and edits ($locale)',
        (tester) async {
      _bigScreen(tester);
      var draft = PurchaseRequestDraft.fromJson({
        'pos_profile': 'Factory',
        'schedule_date': '2099-12-06',
        'note': 'urgent',
        'lines': [
          {
            'item_code': 'OIL',
            'item_name': 'Oil',
            'qty': 10,
            'uom': 'Kg',
            'current_qty': 2.5,
          },
          {'source_text': 'بيض', 'qty': 5, 'confidence': 'low'},
        ],
      });
      await tester.pumpWidget(_host(
        StatefulBuilder(
          builder: (context, setState) => PurchaseRequestDraftCard(
            draft: draft,
            onChanged: (d) => setState(() => draft = d),
          ),
        ),
        locale: locale,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(draft.isComplete, isFalse);

      final qty = find.byKey(ValueKey('pr-qty-${draft.lines[0].id}'));
      await tester.enterText(
        find.descendant(of: qty, matching: find.byType(TextField)),
        '12',
      );
      await tester.pump();
      expect(draft.lines[0].qty, 12);

      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('pr-note')),
          matching: find.byType(TextField),
        ),
        'call me',
      );
      expect(draft.note, 'call me');
    });

    testWidgets('supplier payment card recomputes the split ($locale)',
        (tester) async {
      _bigScreen(tester);
      var draft = SupplierPaymentDraft.fromJson({
        'supplier': 'SUP-1',
        'supplier_name': 'Milkana',
        'amount': 5000,
        'payment_option': 'instapay',
        'posting_date': '2026-12-03',
        'outstanding_total': 7200,
        'invoices': [
          {
            'name': 'PINV-1',
            'bill_no': '551',
            'posting_date': '2026-11-20',
            'outstanding': 4000,
            'allocated': 4000,
          },
          {
            'name': 'PINV-2',
            'bill_no': '560',
            'posting_date': '2026-11-28',
            'outstanding': 3200,
            'allocated': 1000,
          },
        ],
      });
      await tester.pumpWidget(_host(
        StatefulBuilder(
          builder: (context, setState) => SupplierPaymentDraftCard(
            draft: draft,
            onChanged: (d) => setState(() => draft = d),
          ),
        ),
        locale: locale,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('sp-invoices')), findsOneWidget);
      expect(find.text('551 · 2026-11-20'), findsOneWidget);

      final amount = find.descendant(
        of: find.byKey(const ValueKey('sp-amount')),
        matching: find.byType(TextField),
      );
      await tester.enterText(amount, '6000');
      await tester.pump();
      expect(draft.amount, 6000);
      expect(draft.invoices.map((i) => i.allocated), [4000, 2000]);
      expect(draft.isComplete, isTrue);

      await tester.enterText(amount, '9000');
      await tester.pump();
      expect(draft.exceedsOutstanding, isTrue);
      expect(draft.isComplete, isFalse);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(SupplierPaymentDraftCard)),
      );
      expect(
        find.text(l10n.assistantAmountExceedsOutstanding('7,200.00')),
        findsOneWidget,
      );
    });

    testWidgets('stock transfer card warns over available ($locale)',
        (tester) async {
      _bigScreen(tester);
      var draft = StockTransferDraft.fromJson({
        'from_warehouse': 'Factory - J',
        'to_warehouse': 'Dokki - J',
        'to_label': 'Dokki',
        'lines': [
          {
            'item_code': 'Mango Large',
            'item_name': 'Mango Large',
            'qty': 20,
            'uom': 'Nos',
            'available_qty': 31,
            'confidence': 'high',
          },
        ],
      });
      await tester.pumpWidget(_host(
        StatefulBuilder(
          builder: (context, setState) => StockTransferDraftCard(
            draft: draft,
            options: const AssistantTransferOptions(
              from: [
                AssistantWarehouseOption(
                  warehouse: 'Factory - J',
                  label: 'Factory',
                ),
              ],
              to: [
                AssistantWarehouseOption(warehouse: 'Dokki - J', label: 'Dokki'),
                AssistantWarehouseOption(warehouse: 'Nasr - J', label: 'Nasr'),
              ],
            ),
            onChanged: (d) => setState(() => draft = d),
          ),
        ),
        locale: locale,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final l10n = AppLocalizations.of(
        tester.element(find.byType(StockTransferDraftCard)),
      );
      expect(find.text(l10n.assistantQtyOverAvailable), findsNothing);
      expect(find.text(l10n.assistantAvailableQty('31')), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byKey(ValueKey('st-qty-${draft.lines[0].id}')),
          matching: find.byType(TextField),
        ),
        '40',
      );
      await tester.pump();
      expect(draft.lines[0].qty, 40);
      expect(find.text(l10n.assistantQtyOverAvailable), findsOneWidget);
      // A warning only: the draft can still be confirmed.
      expect(draft.isComplete, isTrue);
    });
  }

  testWidgets('expense card shows the payment-source dropdown (G1)',
      (tester) async {
    _bigScreen(tester);
    var draft = ExpenseDraft.fromJson({
      'amount': 150,
      'reason_account': 'Transport - J',
      'expense_date': '2026-12-03',
    });
    await tester.pumpWidget(_host(
      StatefulBuilder(
        builder: (context, setState) => ExpenseDraftCard(
          draft: draft,
          paymentSources: const [
            AssistantPaymentSource(
              account: 'Custody Reem - J',
              label: 'Reem custody',
              category: 'custody',
            ),
            AssistantPaymentSource(account: 'Cash HQ - J', label: 'HQ cash'),
          ],
          onChanged: (d) => setState(() => draft = d),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(draft.isComplete, isFalse);
    await tester.tap(find.byKey(const ValueKey('exp-paysrc-2-null')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reem custody').last);
    await tester.pumpAndSettle();
    expect(draft.payingAccount, 'Custody Reem - J');
    expect(draft.isComplete, isTrue);
  });

  testWidgets('screen: new kind chips, failed confirm -> Try again (G4)',
      (tester) async {
    _bigScreen(tester);
    final repo = _ScreenRepo();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        purchaseServiceProvider.overrideWithValue(_FakePurchaseService()),
        assistantNotifierProvider
            .overrideWith((ref) => AssistantNotifier(repo)),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AssistantScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    final l10n =
        AppLocalizations.of(tester.element(find.byType(AssistantScreen)));
    await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.assistantKindRequest), findsOneWidget);
    expect(find.text(l10n.assistantKindPaySupplier), findsOneWidget);
    expect(find.text(l10n.assistantKindSendStock), findsOneWidget);
    // Not allowed by bootstrap.
    expect(find.text(l10n.assistantKindProduction), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, 'need oil');

    await tester.pump();
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.byType(PurchaseRequestDraftCard), findsOneWidget);

    await tester.tap(find.text(l10n.commonConfirm));
    await tester.pumpAndSettle();
    // Failed: the card is still there, the reason is on it, the button says
    // "Try again".
    expect(find.byType(PurchaseRequestDraftCard), findsOneWidget);
    expect(find.text(l10n.assistantTryAgain), findsOneWidget);
    expect(find.textContaining('Oil is disabled'), findsWidgets);

    await tester.tap(find.text(l10n.assistantTryAgain));
    await tester.pumpAndSettle();
    expect(repo.confirmCalls, 2);
    expect(find.text(l10n.assistantDoneTitle), findsOneWidget);
  });
}

class _ScreenRepo extends AssistantRepository {
  _ScreenRepo() : super(Dio());

  int confirmCalls = 0;

  @override
  Future<AssistantBootstrap> bootstrap() async => AssistantBootstrap.fromJson({
        'kinds': {
          'purchase_request': true,
          'supplier_payment': true,
          'stock_transfer': true,
          'production': false,
        },
        'pos_profiles': [
          {'name': 'Factory', 'warehouse': 'Factory - J'},
        ],
      });

  @override
  Future<AssistantInterpretResult> interpret({
    String? text,
    String? audioData,
    String? audioMime,
    String? imageData,
    String? imageMime,
    String? kind,
    String? posProfile,
    String? followUpOf,
    String? thread,
    List<AssistantImageInput>? images,
  }) async =>
      AssistantInterpretResult.fromJson({
        'request': 'AST-7',
        'kind': 'purchase_request',
        'draft': {
          'lines': [
            {'item_code': 'OIL', 'item_name': 'Oil', 'qty': 10, 'uom': 'Kg'},
          ],
        },
      });

  @override
  Future<AssistantConfirmResult> confirm({
    required String request,
    required AssistantDraft draft,
  }) async {
    confirmCalls++;
    if (confirmCalls == 1) {
      throw DioException(
        requestOptions: RequestOptions(path: '/x'),
        response: Response(
          requestOptions: RequestOptions(path: '/x'),
          statusCode: 417,
          data: {'exception': 'frappe.exceptions.ValidationError: Oil is disabled'},
        ),
      );
    }
    return AssistantConfirmResult.fromJson({
      'ok': true,
      'request': request,
      'kind': draft.kind,
      'result_doctype': 'Material Request',
      'result_name': 'MR-1',
    });
  }
}
