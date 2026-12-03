import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';

Map<String, dynamic> _wire(AssistantDraft d) => jsonDecode(
      buildConfirmPayload(request: 'AST-1', draft: d)['draft'] as String,
    ) as Map<String, dynamic>;

void main() {
  group('bootstrap (Version 3)', () {
    test('new kinds become chips in order; approval queues are kept', () {
      final boot = AssistantBootstrap.fromJson({
        'kinds': {
          'stock_question': true,
          'ask': true,
          'approval': true,
          'undo': true,
          'delivery': false,
          'sales_order': true,
        },
        'approval_queues': ['expense', 'receipt'],
        'pos_profiles': const [],
      });
      expect(boot.allowedKinds, [
        'stock_question',
        'ask',
        'approval',
        'undo',
        'sales_order',
      ]);
      expect(boot.approvalQueues, ['expense', 'receipt']);
    });

    test('an older server sends no approval queues', () {
      final boot = AssistantBootstrap.fromJson({
        'kinds': {'expense': true},
        'pos_profiles': const [],
      });
      expect(boot.approvalQueues, isEmpty);
    });
  });

  group('ask answer', () {
    test('rows, tools and the spoken line', () {
      final r = AssistantInterpretResult.fromJson({
        'request': 'AST-9',
        'kind': 'ask',
        'status': 'Answered',
        'answer': 'تحتاج 12.5 كيلو مانجا',
        'say': 'تحتاج اتناشر كيلو ونص مانجا',
        'rows': [
          {'label': 'Mango', 'value': '12.5 kg'},
          {'label': 'Sugar', 'value': '3 kg'},
        ],
        'tools': [
          {'name': 'get_recipe', 'summary': 'Recipe of Mango Large x 50'},
          {'name': 'calculate', 'summary': '0.25 * 50 = 12.5'},
        ],
      });
      expect(r.isAnswered, isTrue);
      expect(r.hasDraft, isFalse);
      expect(r.rows, isEmpty);
      expect(r.valueRows.map((v) => v.label), ['Mango', 'Sugar']);
      expect(r.valueRows.first.value, '12.5 kg');
      expect(r.tools.map((t) => t.name), ['get_recipe', 'calculate']);
      expect(r.tools.last.summary, '0.25 * 50 = 12.5');
      expect(r.spoken, 'تحتاج اتناشر كيلو ونص مانجا');
      expect(AssistantKind.isAnswerKind('ask'), isTrue);
    });

    test('a stock question keeps its stock rows', () {
      final r = AssistantInterpretResult.fromJson({
        'request': 'AST-1',
        'kind': 'stock_question',
        'status': 'Answered',
        'answer': 'ok',
        'rows': [
          {'item_code': 'A', 'item_name': 'Apple', 'qty': 3},
        ],
      });
      expect(r.rows.single.displayName, 'Apple');
      expect(r.valueRows, isEmpty);
    });

    test('ask_back is spoken when there is no say', () {
      final r = AssistantInterpretResult.fromJson({
        'request': 'AST-3',
        'kind': 'production',
        'draft': {'lines': const []},
        'ask_back': 'كام كيلو؟',
      });
      expect(r.askBack, 'كام كيلو؟');
      expect(r.spoken, 'كام كيلو؟');
      expect(r.hasDraft, isTrue);
    });
  });

  group('briefing', () {
    test('sections, rows and the sentence to read', () {
      final b = AssistantBriefing.fromJson({
        'answer': 'مبيعات امبارح 52000',
        'say': 'صباح الخير. مبيعات امبارح اتنين وخمسين ألف.',
        'rows': [
          {'label': 'Sales', 'value': '52,000'},
        ],
        'sections': [
          {
            'title': 'Yesterday',
            'rows': [
              {'label': 'Nasr City', 'value': '30,000'},
              {'label': 'Dokki', 'value': '22,000'},
            ],
          },
          {'title': '', 'rows': const []},
          {
            'title': 'Approvals',
            'rows': [
              {'label': 'Expenses', 'value': '3'},
            ],
          },
        ],
      });
      expect(b.isEmpty, isFalse);
      expect(b.sections.map((s) => s.title), ['Yesterday', 'Approvals']);
      expect(b.sections.first.rows.last.value, '22,000');
      expect(b.say, startsWith('صباح'));
    });

    test('an empty briefing says so', () {
      expect(AssistantBriefing.fromJson(const {}).isEmpty, isTrue);
    });
  });

  group('approval draft', () {
    ApprovalDraft draft() => ApprovalDraft.fromJson({
          'action': 'approve',
          'queue': 'expense',
          'reason': null,
          'items': [
            {
              'name': 'EXP-1',
              'label': 'Taxi',
              'amount': 80,
              'who': 'Ahmed',
              'date': '2026-12-02',
              'selected': true,
            },
            {'name': 'EXP-2', 'label': 'Gas', 'amount': 120.5, 'who': 'Ahmed'},
            {'name': 'EXP-3', 'selected': false},
            {'label': 'no name'},
          ],
        });

    test('parses items; a nameless one is dropped', () {
      final d = draft();
      expect(d.items.map((i) => i.name), ['EXP-1', 'EXP-2', 'EXP-3']);
      expect(d.items[1].selected, isTrue);
      expect(d.items[2].selected, isFalse);
      expect(d.items[1].amount, 120.5);
      expect(d.isReject, isFalse);
      expect(AssistantDraft.fromJson('approval', draft().toJson()),
          isA<ApprovalDraft>());
    });

    test('only the selected items go to confirm', () {
      final d = draft().toggle('EXP-2', false);
      final wire = _wire(d);
      expect((wire['items'] as List).map((i) => (i as Map)['name']), ['EXP-1']);
      expect((wire['items'] as List).single['selected'], true);
      expect(wire['action'], 'approve');
      expect(wire['queue'], 'expense');
      expect(wire['reason'], isNull);
    });

    test('reject needs a reason and at least one item', () {
      var d = draft().copyWith(action: ApprovalDraft.actionReject);
      expect(d.isComplete, isFalse);
      d = d.copyWith(reason: '  ');
      expect(d.isComplete, isFalse);
      d = d.copyWith(reason: 'duplicate');
      expect(d.isComplete, isTrue);
      expect(_wire(d)['reason'], 'duplicate');
      final none = d.toggle('EXP-1', false).toggle('EXP-2', false);
      expect(none.selectedItems, isEmpty);
      expect(none.isComplete, isFalse);
    });

    test('approve needs no reason and sends none', () {
      final d = draft().copyWith(reason: 'left over');
      expect(d.isComplete, isTrue);
      expect(_wire(d)['reason'], isNull);
    });
  });

  group('undo draft', () {
    final json = {
      'original': 'AST-2026-00040',
      'original_kind': 'expense',
      'result_doctype': 'Jarz Expense',
      'result_name': 'EXP-7',
      'label': 'Taxi 80',
      'undo': 'cancel_expense',
      'effect': 'The expense EXP-7 will be cancelled and 80 returned.',
      'reason': null,
    };

    test('round trip keeps the server fields', () {
      final d = UndoDraft.fromJson(json);
      expect(d.effect, contains('cancelled'));
      expect(d.isComplete, isTrue);
      final back = _wire(d.copyWith(reason: 'wrong amount'));
      expect(back['original'], 'AST-2026-00040');
      expect(back['undo'], 'cancel_expense');
      expect(back['reason'], 'wrong amount');
      expect(back['result_name'], 'EXP-7');
    });

    test('without an undo method it cannot be confirmed', () {
      expect(UndoDraft.fromJson({...json, 'undo': null}).isComplete, isFalse);
    });
  });

  group('delivery draft', () {
    test('parses and flags a different amount', () {
      final d = DeliveryDraft.fromJson({
        'invoice': 'ACC-SINV-2026-16826',
        'invoice_label': '16826 · Mona',
        'invoice_text': '16826',
        'collected_amount': 450,
        'outstanding': 500,
        'recipient_name': null,
      });
      expect(d.amountDiffers, isTrue);
      expect(d.isComplete, isTrue);
      expect(d.copyWith(collectedAmount: 500).amountDiffers, isFalse);
    });

    test('location goes only when attached', () {
      const d = DeliveryDraft(invoice: 'INV-1', collectedAmount: 450);
      expect(_wire(d).containsKey('latitude'), isFalse);
      final located = d.copyWith(
        latitude: 30.05,
        longitude: 31.23,
        accuracyM: 12,
        recipientName: 'Mona',
      );
      final wire = _wire(located);
      expect(wire['latitude'], 30.05);
      expect(wire['longitude'], 31.23);
      expect(wire['accuracy_m'], 12);
      expect(wire['recipient_name'], 'Mona');
      expect(_wire(located.copyWith(clearLocation: true)).containsKey('latitude'),
          isFalse);
    });
  });

  group('delivery code', () {
    test('required code blocks confirm until filled and is sent', () {
      final d = DeliveryDraft.fromJson({
        'invoice': 'INV-1',
        'collected_amount': 100,
        'delivery_code_required': true,
        'delivery_code': null,
      });
      expect(d.isComplete, isFalse);
      final filled = d.copyWith(deliveryCode: '4821');
      expect(filled.isComplete, isTrue);
      expect(_wire(filled)['delivery_code'], '4821');
      expect(
        DeliveryDraft.fromJson({'invoice': 'I', 'collected_amount': 1})
            .isComplete,
        isTrue,
      );
    });
  });

  group('sales order draft', () {
    SalesOrderDraft draft() => SalesOrderDraft.fromJson({
          'customer': 'CUST-1',
          'customer_label': 'Mona Adel',
          'customer_text': 'منى عادل',
          'pos_profile': 'Nasr City',
          'lines': [
            {
              'source_text': 'تيراميسو ميديم',
              'item_code': 'TIR-M',
              'item_name': 'Tiramisu Medium',
              'qty': 2,
              'rate': 150,
              'amount': 300,
              'confidence': 'high',
            },
            {
              'source_text': 'لوتس لارج',
              'item_code': 'LOT-L',
              'item_name': 'Lotus Large',
              'qty': 1,
              'rate': 200,
              'amount': 200,
              'confidence': 'low',
            },
          ],
          'delivery_datetime': '2026-12-04 17:00:00',
          'shipping_address': 'ADDR-1',
          'shipping_address_label': 'Nasr City, street 9',
          'pickup': 0,
          'payment_type': 'cash',
          'total': 500,
          'notes': null,
        });

    test('parses lines, total and flags', () {
      final d = draft();
      expect(d.lines, hasLength(2));
      expect(d.lines.last.isLowConfidence, isTrue);
      expect(d.total, 500);
      expect(d.pickup, isFalse);
      expect(d.missingAddress, isFalse);
      expect(d.isComplete, isTrue);
    });

    test('total follows quantity edits and the wire total matches', () {
      final d = draft();
      final first = d.lines.first.copyWith(qty: 3);
      final edited = d.copyWith(lines: [first, d.lines.last]);
      expect(edited.total, 650);
      final wire = _wire(edited);
      expect(wire['total'], 650);
      expect(wire['pickup'], 0);
      expect(wire['payment_type'], 'cash');
      expect((wire['lines'] as List).first['qty'], 3);
      expect((wire['lines'] as List).first['item_code'], 'TIR-M');
    });

    test('a swapped item loses its rate; an empty order is incomplete', () {
      final d = draft();
      final swapped = d.lines.first.withItem('TIR-L', 'Tiramisu Large');
      expect(swapped.rate, isNull);
      expect(swapped.amount, isNull);
      final next = d.copyWith(lines: [swapped, d.lines.last]);
      expect(next.hasUnpricedLine, isTrue);
      expect(next.total, 200);
      expect(d.copyWith(lines: const []).isComplete, isFalse);
      expect(
        d.copyWith(lines: [d.lines.first.copyWith(qty: 0)]).isComplete,
        isFalse,
      );
    });

    test('a pickup needs no address; a new customer drops the old one', () {
      final noAddr = SalesOrderDraft.fromJson({
        ...draft().toJson(),
        'shipping_address': null,
        'pickup': 0,
      });
      expect(noAddr.missingAddress, isTrue);
      expect(noAddr.copyWith(pickup: true).missingAddress, isFalse);
      final switched = draft().copyWith(customer: 'CUST-2');
      expect(switched.shippingAddress, isNull);
      expect(draft().copyWith(paymentType: 'online').paymentType, 'online');
    });
  });

  group('roster weekly', () {
    test('repeat_weekly round trips and is sent only when on', () {
      final d = RosterChangeDraft.fromJson({
        'action': 'day_off',
        'employee': 'HR-EMP-1',
        'date': '2026-12-04',
        'off_type': 'Weekly Off',
        'repeat_weekly': true,
      });
      expect(d.repeatWeekly, isTrue);
      expect(d.toJson()['repeat_weekly'], true);
      expect(d.copyWith(repeatWeekly: false).toJson().containsKey('repeat_weekly'),
          isFalse);
      expect(d.withoutCover().repeatWeekly, isTrue);
    });

    test('a draft preview object is read as its text and never sent back', () {
      final d = RosterChangeDraft.fromJson({
        'action': 'day_off',
        'repeat_weekly': true,
        'preview': {'text': 'Every week from 2026-12-04', 'change_count': 4},
      });
      expect(d.preview, 'Every week from 2026-12-04');
      expect(d.toJson().containsKey('preview'), isFalse);
      expect(d.copyWith(date: '2026-12-11').preview, d.preview);
    });

    test('the dry-run preview comes with the action', () {
      final r = AssistantInterpretResult.fromJson({
        'request': 'AST-5',
        'kind': 'roster_change',
        'draft': {'action': 'day_off', 'repeat_weekly': true},
        'preview': ['Belal off every Friday', '12 days from 2026-12-04'],
      });
      expect(r.preview, 'Belal off every Friday\n12 days from 2026-12-04');
      final text = AssistantInterpretResult.fromJson({
        'request': 'AST-6',
        'kind': 'roster_change',
        'preview': 'Every Friday',
      });
      expect(text.preview, 'Every Friday');
    });
  });

  group('confirm result and payloads', () {
    test('per-item results of an approval', () {
      final r = AssistantConfirmResult.fromJson({
        'ok': true,
        'request': 'AST-1',
        'kind': 'approval',
        'items': [
          {'name': 'EXP-1', 'label': 'Taxi', 'ok': true},
          {'name': 'EXP-2', 'ok': false, 'error': 'Already approved'},
        ],
      });
      expect(r.itemResults, hasLength(2));
      expect(r.itemResults.first.ok, isTrue);
      expect(r.itemResults.last.ok, isFalse);
      expect(r.itemResults.last.message, 'Already approved');
    });

    test('approval items are read from result.items', () {
      final r = AssistantConfirmResult.fromJson({
        'ok': true,
        'request': 'AST-1',
        'kind': 'approval',
        'result_doctype': null,
        'result': {
          'items': [
            {'name': 'J-1', 'label': 'Rent', 'ok': true, 'error': null},
            {'name': 'J-2', 'ok': false, 'error': 'Closed'},
          ],
        },
      });
      expect(r.itemResults.map((i) => i.ok), [true, false]);
      expect(r.itemResults.last.message, 'Closed');
    });

    test('sales order profiles, item rate and search params', () {
      final boot = AssistantBootstrap.fromJson({
        'kinds': {'sales_order': true},
        'sales_order_profiles': ['Dokki', 'Nasr city'],
        'pos_profiles': const [],
      });
      expect(boot.salesOrderProfiles, ['Dokki', 'Nasr city']);
      final hit = AssistantItemHit.fromJson(
        {'item_code': 'TIR-M', 'item_name': 'Tiramisu', 'rate': 120.5},
      );
      expect(hit.rate, 120.5);
      expect(
        buildSearchItemsParams(kind: 'sales_order', posProfile: 'Dokki'),
        {'query': '', 'kind': 'sales_order', 'limit': 20, 'pos_profile': 'Dokki'},
      );
      final line = SalesOrderLine(itemCode: 'A', qty: 2)
          .withItem('B', 'Bee', rate: 10);
      expect(line.amount, 20);
    });

    test('undo that needs a reason is incomplete without one', () {
      final d = UndoDraft.fromJson({
        'original': 'AST-1',
        'undo': 'cancel_expense',
        'needs_reason': true,
      });
      expect(d.isComplete, isFalse);
      expect(d.copyWith(reason: 'wrong').isComplete, isTrue);
    });

    test('interpret payload carries follow_up_of only when set', () {
      expect(
        buildInterpretPayload(text: 'خليها 25', followUpOf: 'AST-4'),
        {'text': 'خليها 25', 'follow_up_of': 'AST-4'},
      );
      expect(
        buildInterpretPayload(text: 'hi').containsKey('follow_up_of'),
        isFalse,
      );
    });

    test('an already confirmed request opens as confirmed', () {
      final r = AssistantInterpretResult.fromJson({
        'request': 'AST-8',
        'kind': 'expense',
        'status': 'Confirmed',
        'result_doctype': 'Jarz Expense',
        'result_name': 'EXP-9',
      });
      expect(r.isConfirmed, isTrue);
      expect(r.resultName, 'EXP-9');
    });
  });
}
