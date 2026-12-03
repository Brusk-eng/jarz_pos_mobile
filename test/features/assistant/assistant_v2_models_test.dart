import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/constants/api_endpoints.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';

Map<String, dynamic> _paymentJson() => {
      'supplier': 'SUP-1',
      'supplier_name': 'Milkana',
      'supplier_text': 'ميلكانا',
      'amount': 5000,
      'payment_option': 'instapay',
      'posting_date': '2026-12-03',
      'outstanding_total': 7200,
      'invoices': [
        {
          'name': 'ACC-PINV-1',
          'bill_no': '551',
          'posting_date': '2026-11-20',
          'outstanding': 4000,
          'allocated': 4000,
        },
        {
          'name': 'ACC-PINV-2',
          'bill_no': '560',
          'posting_date': '2026-11-28',
          'outstanding': 3200,
          'allocated': 1000,
        },
      ],
      'remarks': null,
    };

void main() {
  group('bootstrap additions', () {
    test('parses transfer and expense_payment_sources', () {
      final boot = AssistantBootstrap.fromJson({
        'kinds': {
          'purchase_request': true,
          'supplier_payment': true,
          'stock_transfer': true,
          'expense': true,
          'stock_question': false,
        },
        'pos_profiles': const [],
        'transfer': {
          'from': [
            {'warehouse': 'Factory - J', 'label': 'Factory'},
          ],
          'to': [
            {'warehouse': 'Dokki - J', 'label': 'Dokki'},
            {'warehouse': 'Nasr - J'},
          ],
        },
        'expense_payment_sources': [
          {'account': 'Custody Reem - J', 'label': 'Reem custody', 'category': 'custody'},
          {'account': '', 'label': 'dropped'},
        ],
      });
      expect(boot.transfer.from.single.warehouse, 'Factory - J');
      expect(boot.transfer.to.map((o) => o.label), ['Dokki', 'Nasr - J']);
      expect(boot.expensePaymentSources.single.account, 'Custody Reem - J');
      expect(boot.expensePaymentSources.single.category, 'custody');
      // Chip order, only the allowed ones.
      expect(boot.allowedKinds, [
        'purchase_request',
        'supplier_payment',
        'expense',
        'stock_transfer',
      ]);
    });

    test('an old server without the keys still parses', () {
      final boot = AssistantBootstrap.fromJson({
        'kinds': {'expense': true},
        'pos_profiles': const [],
      });
      expect(boot.transfer.from, isEmpty);
      expect(boot.transfer.to, isEmpty);
      expect(boot.expensePaymentSources, isEmpty);
    });
  });

  group('purchase_request', () {
    test('parses, round-trips edits and checks the date', () {
      final result = AssistantInterpretResult.fromJson({
        'request': 'AST-1',
        'kind': 'purchase_request',
        'draft': {
          'pos_profile': 'Factory',
          'schedule_date': '2099-12-06',
          'note': 'urgent',
          'lines': [
            {
              'source_text': 'زيت',
              'item_code': 'OIL',
              'item_name': 'Oil',
              'qty': 10,
              'uom': 'Kg',
              'current_qty': 2.5,
              'confidence': 'high',
            },
            {'source_text': 'بيض', 'qty': 5, 'confidence': 'low'},
          ],
        },
      });
      final draft = result.draft! as PurchaseRequestDraft;
      expect(draft.kind, 'purchase_request');
      expect(draft.lines.first.currentQty, 2.5);
      // The second line has no item yet.
      expect(draft.isComplete, isFalse);

      final fixed = draft.copyWith(lines: [
        draft.lines.first,
        draft.lines.last.withItem('EGG', 'Eggs', uom: 'Tray'),
      ]);
      expect(fixed.isComplete, isTrue);
      final json = fixed.toJson();
      expect(json['schedule_date'], '2099-12-06');
      expect(json['pos_profile'], 'Factory');
      final line = (json['lines'] as List).last as Map<String, dynamic>;
      expect(line['item_code'], 'EGG');
      expect(line['uom'], 'Tray');
      expect(line['qty'], 5);

      final past = fixed.copyWith(scheduleDate: '2020-01-01');
      expect(past.isDateInPast(), isTrue);
      expect(past.isComplete, isFalse);
      expect(fixed.copyWith(clearScheduleDate: true).isComplete, isTrue);
    });
  });

  group('supplier_payment', () {
    test('parses the server draft', () {
      final draft = SupplierPaymentDraft.fromJson(_paymentJson());
      expect(draft.supplier, 'SUP-1');
      expect(draft.paymentOption, 'instapay');
      expect(draft.outstandingTotal, 7200);
      expect(draft.invoices.length, 2);
      expect(draft.invoices.last.allocated, 1000);
      expect(draft.isComplete, isTrue);
      expect(draft.toJson()['invoices'], hasLength(2));
    });

    test('re-allocates oldest first when the amount changes', () {
      final draft = SupplierPaymentDraft.fromJson(_paymentJson());
      final more = draft.withAmount(6000);
      expect(more.invoices.map((i) => i.allocated), [4000, 2000]);
      final less = draft.withAmount(1500);
      expect(less.invoices.map((i) => i.allocated), [1500, 0]);
      final exact = draft.withAmount(7200);
      expect(exact.invoices.map((i) => i.allocated), [4000, 3200]);
      expect(more.toJson()['amount'], 6000);
    });

    test('blocks Confirm above the outstanding total, or at 0 or less', () {
      final draft = SupplierPaymentDraft.fromJson(_paymentJson());
      expect(draft.withAmount(7200).isComplete, isTrue);
      final over = draft.withAmount(7200.5);
      expect(over.exceedsOutstanding, isTrue);
      expect(over.isComplete, isFalse);
      expect(draft.withAmount(0).isComplete, isFalse);
      expect(draft.withAmount(-5).isComplete, isFalse);
    });

    test('needs a supplier and a payment method', () {
      final json = _paymentJson()..['payment_option'] = null;
      expect(SupplierPaymentDraft.fromJson(json).isComplete, isFalse);
      final noSupplier = _paymentJson()..['supplier'] = null;
      expect(SupplierPaymentDraft.fromJson(noSupplier).isComplete, isFalse);
    });

    test('a new supplier drops the old one\'s invoices', () {
      final draft = SupplierPaymentDraft.fromJson(_paymentJson())
          .withSupplier('SUP-2', 'Other');
      expect(draft.supplier, 'SUP-2');
      expect(draft.invoices, isEmpty);
      expect(draft.outstandingTotal, isNull);
      // Nothing to compare with on the client; the server checks on confirm.
      expect(draft.withAmount(99999).isComplete, isTrue);
    });
  });

  group('stock_transfer', () {
    Map<String, dynamic> json() => {
          'from_warehouse': 'Factory - J',
          'to_warehouse': 'Dokki - J',
          'to_label': 'Dokki',
          'lines': [
            {
              'source_text': 'مانجو لارج',
              'item_code': 'Mango Large',
              'item_name': 'Mango Large',
              'qty': 20,
              'uom': 'Nos',
              'available_qty': 31,
              'confidence': 'high',
            },
          ],
        };

    test('parses and round-trips', () {
      final draft = StockTransferDraft.fromJson(json());
      expect(draft.isComplete, isTrue);
      expect(draft.lines.single.availableQty, 31);
      final out = draft.toJson();
      expect(out['from_warehouse'], 'Factory - J');
      expect(out['to_label'], 'Dokki');
      expect((out['lines'] as List).single['available_qty'], 31);
    });

    test('more than available warns but does not block', () {
      final draft = StockTransferDraft.fromJson(json());
      final line = draft.lines.single.copyWith(qty: 40);
      final over = draft.copyWith(lines: [line]);
      expect(line.exceedsAvailable, isTrue);
      expect(over.hasOverAvailable, isTrue);
      expect(over.isComplete, isTrue);
    });

    test('same from and to, or an empty line, is incomplete', () {
      final draft = StockTransferDraft.fromJson(json());
      expect(draft.withTo('Factory - J', 'Factory').isComplete, isFalse);
      final zero = draft.copyWith(
        lines: [draft.lines.single.copyWith(qty: 0)],
      );
      expect(zero.isComplete, isFalse);
    });

    test('a different source or item forgets the availability', () {
      final draft = StockTransferDraft.fromJson(json());
      expect(draft.withFrom('Other - J').lines.single.availableQty, isNull);
      expect(draft.withFrom('Factory - J').lines.single.availableQty, 31);
      final swapped = draft.lines.single.withItem('Mango Small', 'Small');
      expect(swapped.availableQty, isNull);
    });
  });

  group('G2 / G3', () {
    test('search_items params and endpoint', () {
      expect(ApiEndpoints.assistantSearchItems,
          '/api/method/jarz_pos.api.assistant.search_items');
      expect(buildSearchItemsParams(query: ' oil ', kind: 'production'),
          {'query': 'oil', 'kind': 'production', 'limit': 20});
    });

    test('item hit carries uoms and bom_name', () {
      final hit = AssistantItemHit.fromJson({
        'item_code': 'JAR',
        'item_name': 'Jar',
        'stock_uom': 'Nos',
        'uoms': ['Nos', 'Carton'],
        'bom_name': 'BOM-1',
      });
      expect(hit.uoms, ['Nos', 'Carton']);
      expect(hit.bomName, 'BOM-1');
      expect(AssistantItemHit.fromJson({'item_code': 'X'}).bomName, isNull);
    });

    test('a picked item sets the production BOM', () {
      final line = ProductionDraftLine(qty: 3);
      final picked = line.withItem('JAR', 'Jar', stockUom: 'Nos', bomName: 'BOM-1');
      expect(picked.bomName, 'BOM-1');
      expect(picked.toJson()['bom_name'], 'BOM-1');
    });

    test('an Answered request has no confirm UI even with a draft', () {
      final result = AssistantInterpretResult.fromJson({
        'request': 'AST-3',
        'kind': 'purchase_request',
        'status': 'Answered',
        'answer': 'hello',
        'draft': {'lines': const []},
      });
      expect(result.isAnswered, isTrue);
      expect(result.hasDraft, isFalse);
    });

    test('confirm payload carries the new kinds as JSON', () {
      final body = buildConfirmPayload(
        request: 'AST-9',
        draft: SupplierPaymentDraft.fromJson(_paymentJson()),
      );
      expect(body['request'], 'AST-9');
      expect(body['draft'], contains('"outstanding_total":7200'));
    });
  });

  test('repository constructs with a Dio (smoke)', () {
    expect(AssistantRepository(Dio()), isNotNull);
  });
}
