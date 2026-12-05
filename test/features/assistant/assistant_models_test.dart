import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/constants/api_endpoints.dart';
import 'package:jarz_pos/src/core/network/dio_provider.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';

/// Sample `interpret` responses, one per kind, shaped exactly as the
/// 2026-12-03 contract (wrapped in Frappe's `message` envelope where the
/// repository would unwrap it).
Map<String, dynamic> _purchaseResponse() => {
      'request': 'AST-2026-00001',
      'kind': 'purchase_invoice',
      'transcript': 'اشترينا من الأمل ٢٠ كيلو سكر بـ ٣٥ و ٥ كرتونة لبن',
      'answer': null,
      'warnings': ['Supplier not matched'],
      'draft': {
        'supplier': null,
        'supplier_name': null,
        'supplier_text': 'الأمل',
        'bill_no': 'F-778',
        'bill_date': '2026-12-02',
        'posting_date': '2026-12-03',
        'is_paid': 1,
        'payment_option': 'cash',
        'remarks': null,
        'total_on_document': 1000,
        'lines': [
          {
            'source_text': 'سكر',
            'item_code': 'SUGAR',
            'item_name': 'Sugar',
            'qty': 20,
            'uom': 'Kg',
            'rate': 35,
            'amount': 700,
            'confidence': 'high',
          },
          {
            'source_text': 'كرتونة لبن',
            'item_code': null,
            'item_name': null,
            'qty': 5,
            'uom': 'Carton',
            'rate': 60.5,
            'amount': 302.5,
            'confidence': 'low',
          },
        ],
      },
      'rows': null,
    };

Map<String, dynamic> _expenseResponse() => {
      'request': 'AST-2026-00002',
      'kind': 'expense',
      'transcript': null,
      'answer': null,
      'warnings': [],
      'draft': {
        'amount': '150.5',
        'reason_account': 'Transport - J',
        'reason_label': 'Transport',
        'expense_date': '2026-12-03',
        'remarks': 'توصيل',
        'pos_profile': 'Nasr City',
        'paying_account': null,
        'period_from': null,
        'period_to': null,
      },
      'rows': null,
    };

Map<String, dynamic> _productionResponse() => {
      'request': 'AST-2026-00003',
      'kind': 'production',
      'transcript': 'عملنا ٣٠ برطمان تيراميسو',
      'answer': null,
      'warnings': ['Tiramisu Jar was already manufactured today'],
      'draft': {
        'posting_datetime': null,
        'lines': [
          {
            'source_text': 'تيراميسو',
            'item_code': 'JAR-TIRA',
            'item_name': 'Tiramisu Jar',
            'qty': 30,
            'bom_name': 'BOM-JAR-TIRA-001',
            'stock_uom': 'Nos',
            'confidence': 'medium',
          },
        ],
      },
      'rows': null,
    };

Map<String, dynamic> _countResponse() => {
      'request': 'AST-2026-00004',
      'kind': 'inventory_count',
      'transcript': null,
      'answer': null,
      'warnings': [],
      'draft': {
        'pos_profile': 'Nasr City',
        'warehouse': 'Nasr City - J',
        'posting_date': '2026-12-03',
        'lines': [
          {
            'source_text': 'لوتس',
            'item_code': 'JAR-LOTUS',
            'item_name': 'Lotus Jar',
            'counted_qty': 12,
            'uom': 'Nos',
            'current_qty': 14.0,
            'confidence': 'high',
          },
        ],
      },
      'rows': null,
    };

Map<String, dynamic> _stockQuestionResponse() => {
      'request': 'AST-2026-00005',
      'kind': 'stock_question',
      'transcript': null,
      'answer': 'عندك ١٤ برطمان لوتس في مدينة نصر.',
      'warnings': [],
      'draft': null,
      'rows': [
        {
          'item_code': 'JAR-LOTUS',
          'item_name': 'Lotus Jar',
          'warehouse': 'Nasr City - J',
          'qty': 14,
          'uom': 'Nos',
        },
      ],
    };

Map<String, dynamic> _unsupportedResponse() => {
      'request': 'AST-2026-00006',
      'kind': 'unsupported',
      'transcript': null,
      'answer': 'أقدر أساعدك في المشتريات والمصروفات والإنتاج والجرد.',
      'warnings': [],
      'draft': null,
      'rows': null,
    };

/// What `confirm` would receive: the decoded `draft` of the request body.
Map<String, dynamic> _confirmDraft(String request, AssistantDraft draft) {
  final body = buildConfirmPayload(request: request, draft: draft);
  expect(body['request'], request);
  // Through a real JSON round trip, as Dio would send it.
  final wire = jsonDecode(jsonEncode(body)) as Map<String, dynamic>;
  return jsonDecode(wire['draft'] as String) as Map<String, dynamic>;
}

void main() {
  group('AssistantBootstrap', () {
    test('keeps only allowed kinds, in chip order', () {
      final boot = AssistantBootstrap.fromJson({
        'kinds': {
          'purchase_invoice': true,
          'expense': true,
          'production': false,
          'inventory_count': 0,
          'stock_question': 1,
        },
        'pos_profiles': [
          {'name': 'Nasr City', 'warehouse': 'Nasr City - J'},
        ],
        'today': '2026-12-03',
        'max_audio_seconds': 90,
      });
      expect(boot.allowedKinds, [
        AssistantKind.purchaseInvoice,
        AssistantKind.expense,
        AssistantKind.stockQuestion,
      ]);
      expect(boot.posProfiles.single.warehouse, 'Nasr City - J');
      expect(boot.maxAudioSeconds, 90);
      expect(boot.today, '2026-12-03');
    });

    test('defaults max_audio_seconds to 120', () {
      final boot = AssistantBootstrap.fromJson({'kinds': {}});
      expect(boot.maxAudioSeconds, 120);
      expect(boot.hasAnyKind, isFalse);
    });
  });

  group('purchase_invoice', () {
    test('parses, needs a supplier and every item, round-trips edits', () {
      final result = AssistantInterpretResult.fromJson(_purchaseResponse());
      expect(result.kind, AssistantKind.purchaseInvoice);
      expect(result.warnings, ['Supplier not matched']);
      final draft = result.draft as PurchaseDraft;
      expect(draft.supplier, isNull);
      expect(draft.supplierText, 'الأمل');
      expect(draft.isPaid, isTrue);
      expect(draft.paymentOption, 'cash');
      expect(draft.lines, hasLength(2));
      expect(draft.lines[1].isMatched, isFalse);
      expect(draft.lines[1].isLowConfidence, isTrue);
      expect(draft.computedTotal, 1002.5);
      expect(draft.totalMismatch, isTrue);
      expect(draft.isComplete, isFalse);

      // The user picks the supplier and the missing item, fixes a rate.
      final edited = draft.copyWith(
        supplier: 'SUP-0007',
        supplierName: 'Al Amal',
        lines: [
          draft.lines[0],
          draft.lines[1].copyWith(
            itemCode: 'MILK-CTN',
            itemName: 'Milk Carton',
            rate: 60,
            confidence: AssistantConfidence.high,
          ),
        ],
      );
      expect(edited.isComplete, isTrue);
      expect(edited.totalMismatch, isFalse);

      final sent = _confirmDraft(result.request, edited);
      expect(sent['supplier'], 'SUP-0007');
      expect(sent['supplier_text'], 'الأمل');
      expect(sent['bill_no'], 'F-778');
      expect(sent['bill_date'], '2026-12-02');
      expect(sent['posting_date'], '2026-12-03');
      expect(sent['is_paid'], 1);
      expect(sent['payment_option'], 'cash');
      expect(sent['total_on_document'], 1000);
      final lines = (sent['lines'] as List).cast<Map<String, dynamic>>();
      expect(lines[1], {
        'source_text': 'كرتونة لبن',
        'item_code': 'MILK-CTN',
        'item_name': 'Milk Carton',
        'qty': 5,
        'uom': 'Carton',
        'rate': 60,
        'amount': 300,
        'confidence': 'high',
      });
      expect(lines[0]['amount'], 700);
    });

    test('absent discount / vat parse to null / "" and are sent back', () {
      final draft = AssistantInterpretResult.fromJson(_purchaseResponse())
          .draft as PurchaseDraft;
      expect(draft.discountOnDocument, isNull);
      expect(draft.vat, '');
      expect(draft.discount, 0);
      final sent = _confirmDraft('AST-1', draft);
      expect(sent.containsKey('discount_on_document'), isTrue);
      expect(sent['discount_on_document'], isNull);
      expect(sent['vat'], '');
    });

    test('round-trips discount_on_document and vat through confirm', () {
      final draft = PurchaseDraft.fromJson({
        'supplier': 'SUP-1',
        'discount_on_document': '90',
        'vat': 'NONE',
        'total_on_document': 4740,
        'lines': [
          {'item_code': 'X', 'qty': 3, 'rate': 1610},
        ],
      });
      expect(draft.discountOnDocument, 90);
      expect(draft.vat, PurchaseDraft.vatNone);

      // Edits keep both keys; copyWith can also set or clear them.
      final edited = draft.copyWith(supplierName: 'S1');
      expect(edited.discountOnDocument, 90);
      expect(edited.vat, 'none');
      final sent = _confirmDraft('AST-2', edited);
      expect(sent['discount_on_document'], 90);
      expect(sent['vat'], 'none');
      expect(sent['total_on_document'], 4740);

      final changed = draft.copyWith(discountOnDocument: 10, vat: 'yes');
      expect(changed.discountOnDocument, 10);
      expect(changed.toJson()['vat'], 'yes');
      final cleared = draft.copyWith(clearDiscountOnDocument: true, vat: '');
      expect(cleared.toJson()['discount_on_document'], isNull);
      expect(cleared.toJson()['vat'], '');

      // Unknown vat values and null fall back to "not stated".
      expect(PurchaseDraft.fromJson({'vat': 'maybe'}).vat, '');
      expect(PurchaseDraft.fromJson({'vat': null}).vat, '');
      expect(
        PurchaseDraft.fromJson({'discount_on_document': null})
            .discountOnDocument,
        isNull,
      );
    });

    test('the printed total is compared net of the discount', () {
      final draft = PurchaseDraft.fromJson({
        'discount_on_document': 90,
        'total_on_document': 4740,
        'lines': [
          {'item_code': 'X', 'qty': 3, 'rate': 1610},
        ],
      });
      expect(draft.linesTotal, 4830);
      expect(draft.computedTotal, 4740);
      expect(draft.totalMismatch, isFalse);

      // Without the discount the same bill is a mismatch.
      final noDiscount = draft.copyWith(clearDiscountOnDocument: true);
      expect(noDiscount.computedTotal, 4830);
      expect(noDiscount.totalMismatch, isTrue);

      // A wrong printed total is still caught with the discount applied.
      final wrong = PurchaseDraft.fromJson({
        'discount_on_document': 90,
        'total_on_document': 4830,
        'lines': [
          {'item_code': 'X', 'qty': 3, 'rate': 1610},
        ],
      });
      expect(wrong.totalMismatch, isTrue);
    });

    test('unpaid drops the payment option; paid needs one', () {
      final draft = AssistantInterpretResult.fromJson(_purchaseResponse())
          .draft as PurchaseDraft;
      final unpaid = draft.copyWith(isPaid: false, clearPaymentOption: true);
      expect(unpaid.toJson()['is_paid'], 0);
      expect(unpaid.toJson()['payment_option'], isNull);
      final paidNoOption = draft.copyWith(
        supplier: 'SUP-1',
        clearPaymentOption: true,
        lines: [draft.lines[0]],
      );
      expect(paidNoOption.isComplete, isFalse);
    });
  });

  group('expense', () {
    test('parses string numbers and round-trips edits', () {
      final result = AssistantInterpretResult.fromJson(_expenseResponse());
      final draft = result.draft as ExpenseDraft;
      expect(draft.amount, 150.5);
      expect(draft.posProfile, 'Nasr City');
      expect(draft.payingAccount, isNull);
      expect(draft.isComplete, isTrue);

      final edited = draft.copyWith(amount: 175, remarks: 'توصيل طلبية');
      final sent = _confirmDraft(result.request, edited);
      expect(sent, {
        'amount': 175,
        'reason_account': 'Transport - J',
        'reason_label': 'Transport',
        'expense_date': '2026-12-03',
        'remarks': 'توصيل طلبية',
        'pos_profile': 'Nasr City',
        'paying_account': null,
        'period_from': null,
        'period_to': null,
      });
    });

    test('a manager source replaces the branch', () {
      final draft = AssistantInterpretResult.fromJson(_expenseResponse())
          .draft as ExpenseDraft;
      final manager = draft.copyWith(
        payingAccount: 'Cash - J',
        clearPosProfile: true,
      );
      expect(manager.toJson()['pos_profile'], isNull);
      expect(manager.toJson()['paying_account'], 'Cash - J');
      expect(manager.isComplete, isTrue);
      expect(
        manager.copyWith(clearPayingAccount: true).isComplete,
        isFalse,
      );
    });
  });

  group('production', () {
    test('parses and round-trips; a new item drops the old BOM', () {
      final result = AssistantInterpretResult.fromJson(_productionResponse());
      final draft = result.draft as ProductionDraft;
      expect(draft.postingDatetime, isNull);
      expect(draft.lines.single.bomName, 'BOM-JAR-TIRA-001');
      expect(draft.isComplete, isTrue);

      final swapped = draft.copyWith(lines: [
        draft.lines.single
            .withItem('JAR-LOTUS', 'Lotus Jar', stockUom: 'Nos')
            .copyWith(qty: 24),
      ], postingDatetime: '2026-12-03 09:30:00');
      final sent = _confirmDraft(result.request, swapped);
      expect(sent['posting_datetime'], '2026-12-03 09:30:00');
      expect((sent['lines'] as List).single, {
        'source_text': 'تيراميسو',
        'item_code': 'JAR-LOTUS',
        'item_name': 'Lotus Jar',
        'qty': 24,
        'bom_name': null,
        'stock_uom': 'Nos',
        'confidence': 'high',
      });

      final now = swapped.copyWith(clearPostingDatetime: true);
      expect(now.toJson()['posting_datetime'], isNull);
    });
  });

  group('inventory_count', () {
    test('parses and round-trips; zero is a valid count', () {
      final result = AssistantInterpretResult.fromJson(_countResponse());
      final draft = result.draft as InventoryCountDraft;
      expect(draft.warehouse, 'Nasr City - J');
      expect(draft.lines.single.currentQty, 14);
      final edited = draft.copyWith(lines: [
        draft.lines.single.copyWith(countedQty: 0),
      ]);
      expect(edited.isComplete, isTrue);
      final sent = _confirmDraft(result.request, edited);
      expect(sent['pos_profile'], 'Nasr City');
      expect(sent['warehouse'], 'Nasr City - J');
      expect(sent['posting_date'], '2026-12-03');
      expect((sent['lines'] as List).single, {
        'source_text': 'لوتس',
        'item_code': 'JAR-LOTUS',
        'item_name': 'Lotus Jar',
        'counted_qty': 0,
        'uom': 'Nos',
        'current_qty': 14,
        'confidence': 'high',
      });
    });
  });

  group('answers', () {
    test('stock_question carries rows and no draft', () {
      final result = AssistantInterpretResult.fromJson(_stockQuestionResponse());
      expect(result.hasDraft, isFalse);
      expect(result.answer, contains('لوتس'));
      expect(result.rows.single.qty, 14);
      expect(result.rows.single.warehouse, 'Nasr City - J');
    });

    test('unsupported carries only an answer', () {
      final result = AssistantInterpretResult.fromJson(_unsupportedResponse());
      expect(result.kind, AssistantKind.unsupported);
      expect(result.hasDraft, isFalse);
      expect(result.rows, isEmpty);
      expect(result.answer, isNotEmpty);
    });
  });

  test('confirm result', () {
    final confirmed = AssistantConfirmResult.fromJson({
      'ok': true,
      'request': 'AST-2026-00001',
      'kind': 'purchase_invoice',
      'result_doctype': 'Purchase Invoice',
      'result_name': 'ACC-PINV-2026-00123',
      'message': 'Purchase invoice created',
      'result': {'name': 'ACC-PINV-2026-00123'},
    });
    expect(confirmed.ok, isTrue);
    expect(confirmed.resultDoctype, 'Purchase Invoice');
    expect(confirmed.resultName, 'ACC-PINV-2026-00123');
    expect(confirmed.alreadyConfirmed, isFalse);

    // A repeated confirm: stored result, `result: null`, never posted twice.
    final repeat = AssistantConfirmResult.fromJson({
      'ok': true,
      'already_confirmed': true,
      'request': 'AST-2026-00001',
      'kind': 'purchase_invoice',
      'result_doctype': 'Purchase Invoice',
      'result_name': 'ACC-PINV-2026-00123',
      'message': null,
      'result': null,
    });
    expect(repeat.alreadyConfirmed, isTrue);
    expect(repeat.resultName, 'ACC-PINV-2026-00123');
    expect(repeat.message, isNull);
  });

  test('interpret payload sends only what is set', () {
    expect(
      buildInterpretPayload(text: '  ', imageData: 'AAA', imageMime: 'image/jpeg',
          kind: 'purchase_invoice', posProfile: 'Nasr City'),
      {
        'image_data': 'AAA',
        'image_mime': 'image/jpeg',
        'kind': 'purchase_invoice',
        'pos_profile': 'Nasr City',
      },
    );
    expect(
      buildInterpretPayload(audioData: 'BBB', audioMime: 'audio/mp4'),
      {'audio_data': 'BBB', 'audio_mime': 'audio/mp4'},
    );
  });

  test('assistant calls are never queued for offline replay', () {
    for (final path in [
      ApiEndpoints.assistantInterpret,
      ApiEndpoints.assistantConfirm,
      ApiEndpoints.assistantDiscard,
    ]) {
      expect(
        shouldQueueForOfflineReplay(RequestOptions(path: path, method: 'POST')),
        isFalse,
        reason: path,
      );
    }
  });
}
