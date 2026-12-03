import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/assistant_answer_view.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/expense_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/inventory_count_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/production_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/purchase_draft_card.dart';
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

Widget _host(Widget child, {String locale = 'ar'}) {
  return ProviderScope(
    overrides: [
      purchaseServiceProvider.overrideWithValue(_FakePurchaseService()),
      assistantExpenseOptionsProvider.overrideWith(
        (ref) async => ExpenseBootstrap.fromJson({
          'is_manager': false,
          'reasons': [
            {
              'account': 'Transport - J',
              'label': 'Transport',
              'label_ar': 'مواصلات',
            },
          ],
          'payment_sources': [
            {
              'id': 'Nasr City',
              'account': 'Cash Nasr - J',
              'label': 'Nasr City',
              'category': 'pos_profile',
              'pos_profile': 'Nasr City',
            },
          ],
        }),
      ),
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

void main() {
  for (final locale in ['ar', 'en']) {
    testWidgets('purchase card renders and edits ($locale)', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);

      PurchaseDraft draft = PurchaseDraft.fromJson({
        'supplier': null,
        'supplier_text': 'الأمل',
        'bill_no': 'F-1',
        'is_paid': 1,
        'payment_option': null,
        'total_on_document': 1000,
        'lines': [
          {
            'source_text': 'سكر',
            'item_code': 'SUGAR',
            'item_name': 'Sugar',
            'qty': 20,
            'uom': 'Kg',
            'rate': 35,
            'confidence': 'low',
          },
          {
            'source_text': 'لبن',
            'item_code': null,
            'qty': 5,
            'uom': 'Carton',
            'rate': 60,
            'confidence': 'low',
          },
        ],
      });
      await tester.pumpWidget(_host(
        StatefulBuilder(
          builder: (context, setState) => PurchaseDraftCard(
            draft: draft,
            onChanged: (d) => setState(() => draft = d),
          ),
        ),
        locale: locale,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(draft.isComplete, isFalse);

      // Change the first line's qty through its field.
      final qtyField = find.byKey(ValueKey('pl-qty-${draft.lines[0].id}'));
      expect(qtyField, findsOneWidget);
      await tester.enterText(
        find.descendant(of: qtyField, matching: find.byType(TextField)),
        '10',
      );
      await tester.pump();
      expect(draft.lines[0].qty, 10);
      expect(draft.lines[0].amount, 350);
    });

    testWidgets('expense, production, count, answer render ($locale)',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_host(
        Column(
          children: [
            ExpenseDraftCard(
              draft: ExpenseDraft.fromJson({
                'amount': 150,
                'reason_account': 'Transport - J',
                'expense_date': '2026-12-03',
                'pos_profile': 'Nasr City',
              }),
              onChanged: (_) {},
            ),
            ProductionDraftCard(
              draft: ProductionDraft.fromJson({
                'posting_datetime': '2026-12-03 09:30:00',
                'lines': [
                  {
                    'item_code': 'JAR-TIRA',
                    'item_name': 'Tiramisu Jar',
                    'qty': 30,
                    'bom_name': 'BOM-1',
                    'stock_uom': 'Nos',
                    'confidence': 'high',
                  },
                  {'source_text': 'لوتس', 'qty': 5, 'confidence': 'low'},
                ],
              }),
              onChanged: (_) {},
            ),
            InventoryCountDraftCard(
              draft: InventoryCountDraft.fromJson({
                'pos_profile': 'Nasr City',
                'warehouse': 'Nasr City - J',
                'posting_date': '2026-12-03',
                'lines': [
                  {
                    'item_code': 'JAR-LOTUS',
                    'item_name': 'Lotus Jar',
                    'counted_qty': 12,
                    'uom': 'Nos',
                    'current_qty': 14,
                    'confidence': 'high',
                  },
                ],
              }),
              posProfiles: const [
                AssistantPosProfile(
                  name: 'Nasr City',
                  warehouse: 'Nasr City - J',
                ),
              ],
              onChanged: (_) {},
            ),
            AssistantAnswerView(
              result: AssistantInterpretResult.fromJson({
                'request': 'AST-1',
                'kind': 'stock_question',
                'answer': 'عندك ١٤ برطمان لوتس.',
                'rows': [
                  {
                    'item_code': 'JAR-LOTUS',
                    'item_name': 'Lotus Jar',
                    'warehouse': 'Nasr City - J',
                    'qty': 14,
                    'uom': 'Nos',
                  },
                ],
              }),
            ),
          ],
        ),
        locale: locale,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Lotus Jar'), findsWidgets);
    });
  }
}
