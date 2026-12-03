import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_speech.dart';

Map<String, dynamic> _result(String kind, Map<String, dynamic> draft) => {
      'request': 'AST-2026-0001',
      'kind': kind,
      'draft': draft,
      'rows': null,
      'say': 'تمام',
    };

void main() {
  group('Release 2 drafts parse and round-trip', () {
    test('monthly_payment (recurring) with due / paid / remaining', () {
      final r = AssistantInterpretResult.fromJson(_result('monthly_payment', {
        'target': 'recurring',
        'recurring_expense': 'REXP-0003',
        'expense_name': 'Dokki rent',
        'target_text': 'إيجار الدقي',
        'month': '2026-12',
        'amount': 5500,
        'paying_account': 'Cash - J',
        'payment_date': '2026-12-03',
        'due_amount': 5500,
        'paid_amount': 0,
        'remaining': 5500,
      }));
      final d = r.draft! as MonthlyPaymentDraft;
      expect(d.isSalary, isFalse);
      expect(d.targetCode, 'REXP-0003');
      expect(d.remaining, 5500);
      expect(d.isComplete, isTrue);
      expect(d.exceedsRemaining, isFalse);
      expect(d.toJson()['recurring_expense'], 'REXP-0003');
      expect(d.toJson()['amount'], 5500);
      expect(d.copyWith(amount: 6000).exceedsRemaining, isTrue);
    });

    test('monthly_payment salary: missing employee / account blocks Confirm',
        () {
      final d = MonthlyPaymentDraft.fromJson({
        'target': 'salary',
        'employee': null,
        'employee_name': null,
        'target_text': 'بلال',
        'month': '2026-11',
        'amount': 3000,
        'payment_date': '2026-12-03',
      });
      expect(d.isSalary, isTrue);
      expect(d.isComplete, isFalse);
      final picked = d.withTarget(
        target: 'salary',
        code: 'HR-EMP-00012',
        label: 'Belal',
      );
      expect(picked.isComplete, isFalse); // still no paying account
      final full = picked.copyWith(payingAccount: 'Cash - J');
      expect(full.isComplete, isTrue);
      expect(full.toJson()['employee'], 'HR-EMP-00012');
      expect(full.toJson()['recurring_expense'], isNull);
      // A different month drops the server's due / paid numbers.
      expect(
        MonthlyPaymentDraft.fromJson({
          'target': 'recurring',
          'recurring_expense': 'R',
          'due_amount': 10,
          'remaining': 10,
        }).withMonth('2026-12').remaining,
        isNull,
      );
    });

    test('journey_note needs a party, a date and a note', () {
      final d = JourneyNoteDraft.fromJson({
        'reference_doctype': 'Lead',
        'reference_name': 'CRM-LEAD-2026-00123',
        'reference_label': 'Sigma Cafe',
        'reference_text': 'سيجما',
        'entry_date': '2026-12-03',
        'entry_type': 'Visit',
        'note': 'عايزين عينة',
        'outcome': 'Sample Requested',
        'next_action': 'Call them',
        'next_action_date': '2026-12-06',
        'confidence': 'medium',
      });
      expect(d.isComplete, isTrue);
      expect(d.toJson()['confidence'], 'medium');
      expect(d.toJson()['next_action_date'], '2026-12-06');
      expect(d.copyWith(note: '  ').isComplete, isFalse);
      final none = JourneyNoteDraft.fromJson({'reference_text': 'x', 'note': 'n'});
      expect(none.isComplete, isFalse);
      final cleared = d.copyWith(clearNextActionDate: true, clearOutcome: true);
      expect(cleared.toJson()['next_action_date'], isNull);
      expect(cleared.toJson()['outcome'], isNull);
    });

    test('new_lead keeps possible duplicates and blanks become null', () {
      final d = NewLeadDraft.fromJson({
        'lead_name': 'Blue Cafe',
        'company_name': 'Blue Cafe',
        'mobile_no': '0100',
        'primary_area': 'التجمع',
        'possible_duplicates': [
          {'name': 'CRM-LEAD-1', 'lead_name': 'Blue'},
        ],
      });
      expect(d.possibleDuplicates.single.name, 'CRM-LEAD-1');
      expect(d.isComplete, isTrue);
      final json = d.copyWith(notes: '   ').toJson();
      expect(json['notes'], isNull);
      expect(json['mobile_no'], '0100');
      expect(d.copyWith(leadName: '').isComplete, isFalse);
    });

    test('task needs a title and an assignee', () {
      final d = TaskDraft.fromJson({
        'title': 'Call the supplier',
        'assigned_to': null,
        'assigned_text': 'أحمد',
        'due_date': '2026-12-06',
        'priority': 'Normal',
      });
      expect(d.isComplete, isFalse);
      final picked = d.withAssignee('ahmed@x', 'Ahmed');
      expect(picked.isComplete, isTrue);
      expect(picked.toJson()['assigned_to'], 'ahmed@x');
      expect(picked.copyWith(clearDueDate: true).toJson()['due_date'], isNull);
    });

    test('order_note needs an order and a note', () {
      final d = OrderNoteDraft.fromJson({
        'invoice': 'ACC-SINV-2026-16826',
        'invoice_label': '16826 · Mona Adel · 450',
        'invoice_text': '16826',
        'note': 'Customer wants delivery after 5',
      });
      expect(d.isComplete, isTrue);
      expect(OrderNoteDraft.fromJson({'invoice_text': '1', 'note': 'n'}).isComplete,
          isFalse);
      expect(d.withInvoice('ACC-2', 'two').toJson()['invoice'], 'ACC-2');
    });

    test('label_order needs a label and sheets; a new label drops stock', () {
      final d = LabelOrderDraft.fromJson({
        'label': 'LBL-0042',
        'label_text': 'مانجو لارج سيجما',
        'customer': 'Sigma',
        'item_code': 'Mango Large',
        'qty_sheets': 3,
        'on_hand': 12,
        'per_sheet': 18,
      });
      expect(d.isComplete, isTrue);
      expect(d.labelDisplay, 'Mango Large · Sigma');
      expect(d.toJson()['qty_sheets'], 3);
      final other = d.withLabel('LBL-9', 'Other');
      expect(other.onHand, isNull);
      expect(other.labelDisplay, 'Other');
      expect(d.copyWith(qtySheets: 0).isComplete, isFalse);
      expect(other.toJson().containsKey('label_title'), isFalse);
    });

    test('roster_change: day off with cover needs the cover shift', () {
      final d = RosterChangeDraft.fromJson({
        'action': 'day_off',
        'employee': 'HR-EMP-00012',
        'employee_name': 'Belal',
        'date': '2026-12-05',
        'off_type': 'Weekly Off',
        'covered_by': 'HR-EMP-00020',
        'covered_by_name': 'Karim',
        'cover_shift_type': null,
      });
      expect(d.isComplete, isFalse);
      final ok = d.copyWith(coverShiftType: 'Branch Morning');
      expect(ok.isComplete, isTrue);
      expect(ok.withoutCover().toJson()['covered_by'], isNull);
      expect(ok.withoutCover().toJson()['cover_shift_type'], isNull);
      expect(ok.withoutCover().isComplete, isTrue);
      expect(ok.copyWith(coveredBy: 'HR-EMP-00012').isComplete, isFalse);
    });

    test('roster_change shift needs a shift type', () {
      final d = RosterChangeDraft.fromJson({
        'action': 'shift',
        'employee': 'E',
        'date': '2026-12-04',
      });
      expect(d.isComplete, isFalse);
      expect(d.copyWith(shiftType: 'Branch Morning').isComplete, isTrue);
      expect(RosterChangeDraft.fromJson({'action': 'weird'}).action, isNull);
    });

    test('every new kind goes through AssistantDraft.fromJson and confirm', () {
      const kinds = {
        'monthly_payment': <String, dynamic>{'target': 'salary'},
        'journey_note': <String, dynamic>{'note': 'n'},
        'new_lead': <String, dynamic>{'lead_name': 'L'},
        'task': <String, dynamic>{'title': 'T'},
        'order_note': <String, dynamic>{'note': 'n'},
        'label_order': <String, dynamic>{'qty_sheets': 2},
        'roster_change': <String, dynamic>{'action': 'shift'},
      };
      for (final entry in kinds.entries) {
        final draft = AssistantDraft.fromJson(entry.key, entry.value)!;
        expect(draft.kind, entry.key);
        final payload = buildConfirmPayload(request: 'AST-1', draft: draft);
        expect(payload['request'], 'AST-1');
        final sent = jsonDecode(payload['draft'] as String) as Map;
        expect(sent, isNotEmpty);
        // Every parsed field is written back under the same key.
        for (final key in entry.value.keys) {
          expect(sent.containsKey(key), isTrue, reason: '${entry.key}.$key');
        }
      }
      expect(AssistantDraft.fromJson('business_question', {'a': 1}), isNull);
    });
  });

  group('interpret result', () {
    test('more[] becomes further actions; old fields stay the first', () {
      final r = AssistantInterpretResult.fromJson({
        'request': 'AST-1',
        'kind': 'expense',
        'transcript': 'ادفع ايجار وكلم المورد',
        'say': 'أول واحدة',
        'batch': 'AST-1',
        'draft': {'amount': 80},
        'more': [
          _result('task', {'title': 'Call'}),
          {
            'request': 'AST-3',
            'kind': 'business_question',
            'status': 'Answered',
            'answer': 'مبيعات النهاردة 12000',
            'say': 'مبيعات النهاردة 12000',
            'rows': [
              {'label': 'Nasr City', 'value': '7000'},
              {'label': 'Total', 'value': '12000'},
            ],
          },
        ],
      });
      expect(r.kind, 'expense');
      expect(r.say, 'أول واحدة');
      expect(r.more, hasLength(2));
      expect(r.allActions, hasLength(3));
      expect(r.more.first.draft, isA<TaskDraft>());
      final q = r.more.last;
      expect(q.isAnswered, isTrue);
      expect(q.hasDraft, isFalse);
      expect(q.valueRows.map((e) => e.label), ['Nasr City', 'Total']);
      expect(q.rows, isEmpty);
      expect(q.spoken, 'مبيعات النهاردة 12000');
    });

    test('a v1.1 response without say / more still parses', () {
      final r = AssistantInterpretResult.fromJson({
        'request': 'AST-1',
        'kind': 'stock_question',
        'status': 'Answered',
        'answer': 'x',
        'rows': [
          {'item_code': 'A', 'qty': 3, 'warehouse': 'W'},
        ],
      });
      expect(r.more, isEmpty);
      expect(r.say, isNull);
      expect(r.rows.single.qty, 3);
      expect(r.valueRows, isEmpty);
      expect(r.spoken, 'x');
    });
  });

  group('bootstrap', () {
    test('new kinds, monthly sources and roster options', () {
      final b = AssistantBootstrap.fromJson({
        'kinds': {
          'expense': true,
          'monthly_payment': true,
          'journey_note': false,
          'task': true,
          'business_question': true,
          'roster_change': true,
        },
        'pos_profiles': [],
        'monthly_payment_sources': [
          {'account': 'Cash - J', 'label': 'Cash', 'label_ar': 'نقدية'},
        ],
        'roster': {
          'shift_types': [
            'Branch Morning',
            {'name': 'Branch Night', 'label': 'Night'},
          ],
          'off_types': ['Weekly Off'],
        },
        'business_topics': ['sales', 'cash'],
      });
      expect(b.businessTopics, ['sales', 'cash']);
      expect(b.allowedKinds, [
        'expense',
        'monthly_payment',
        'task',
        'roster_change',
        'business_question',
      ]);
      expect(b.monthlyPaymentSources.single.account, 'Cash - J');
      expect(b.roster.shiftTypes.map((o) => o.value),
          ['Branch Morning', 'Branch Night']);
      expect(b.roster.shiftTypes.last.label, 'Night');
      expect(b.roster.offTypes.single.value, 'Weekly Off');
    });

    test('an older server sends none of it', () {
      final b = AssistantBootstrap.fromJson({
        'kinds': {'expense': true},
        'pos_profiles': [],
      });
      expect(b.monthlyPaymentSources, isEmpty);
      expect(b.roster.shiftTypes, isEmpty);
    });
  });

  test('ref hits parse value / label / sub', () {
    final hit = AssistantRefHit.fromJson(
      {'value': 'Lead::CRM-1', 'label': 'Sigma', 'sub': 'Maadi'},
    );
    expect(hit.value, 'Lead::CRM-1');
    expect(hit.sub, 'Maadi');
    expect(AssistantRefHit.fromJson({'value': 'X'}).label, 'X');
  });

  test('speech picks ar-EG for Arabic letters, else en-US', () {
    expect(AssistantSpeech.languageFor('تمام، أأكدها؟'), 'ar-EG');
    expect(AssistantSpeech.languageFor('Milkana 10 cartons'), 'en-US');
    expect(AssistantSpeech.languageFor('Milkana ميلكانا'), 'ar-EG');
  });
}
