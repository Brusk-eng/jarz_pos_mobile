import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/presentation/assistant_screen.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/assistant_answer_view.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/assistant_card_parts.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/journey_note_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/label_order_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/monthly_payment_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/new_lead_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/order_note_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/roster_change_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/task_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';

import 'assistant_r2_notifier_test.dart' show FakeSpeech, FakeSpeakerStore, MultiRepo;

class _RefRepo extends AssistantRepository {
  _RefRepo() : super(Dio());

  final calls = <String>[];

  @override
  Future<List<AssistantRefHit>> searchRefs({
    required String kind,
    String query = '',
    int limit = 20,
  }) async {
    calls.add('$kind:$query');
    switch (kind) {
      case 'user':
        return const [AssistantRefHit(value: 'ahmed@x', label: 'Ahmed')];
      case 'party':
        return const [
          AssistantRefHit(value: 'Lead::CRM-LEAD-9', label: 'Sigma Cafe'),
        ];
      case 'invoice':
        return const [
          AssistantRefHit(value: 'ACC-SINV-1', label: '1 · Mona · 450'),
        ];
      case 'label':
        return const [AssistantRefHit(value: 'LBL-7', label: 'Mango Large')];
      case 'employee':
        return const [AssistantRefHit(value: 'HR-EMP-1', label: 'Belal')];
      default:
        return const [AssistantRefHit(value: 'REXP-1', label: 'Dokki rent')];
    }
  }
}

/// Hosts one card; [build] gets the live draft and the setter, and [probe]
/// receives the latest draft after every edit.
class _Host<T extends AssistantDraft> extends StatefulWidget {
  const _Host({required this.initial, required this.build, required this.probe});

  final T initial;
  final Widget Function(T draft, ValueChanged<T> set) build;
  final void Function(T draft) probe;

  @override
  State<_Host<T>> createState() => _HostState<T>();
}

class _HostState<T extends AssistantDraft> extends State<_Host<T>> {
  late T draft = widget.initial;

  @override
  Widget build(BuildContext context) => widget.build(draft, (d) {
        setState(() => draft = d);
        widget.probe(d);
      });
}

Future<void> _pump<T extends AssistantDraft>(
  WidgetTester tester, {
  required T initial,
  required Widget Function(T draft, ValueChanged<T> set) build,
  required void Function(T draft) probe,
  String locale = 'en',
  AssistantRepository? repo,
}) async {
  tester.view.physicalSize = const Size(1080, 3200);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      if (repo != null) assistantRepositoryProvider.overrideWithValue(repo),
    ],
    child: MaterialApp(
      locale: Locale(locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: _Host<T>(initial: initial, build: build, probe: probe),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _payload(AssistantDraft d) => jsonDecode(
      buildConfirmPayload(request: 'AST-1', draft: d)['draft'] as String,
    ) as Map<String, dynamic>;

void main() {
  for (final locale in ['en', 'ar']) {
    group('Release 2 cards ($locale)', () {
      testWidgets('monthly payment: pick expense, account, then confirm shape',
          (tester) async {
        var latest = MonthlyPaymentDraft.fromJson({
          'target': 'recurring',
          'target_text': 'إيجار الدقي',
          'month': '2026-12',
          'amount': 5500,
          'payment_date': '2026-12-03',
          'due_amount': 5500,
          'paid_amount': 0,
          'remaining': 5500,
        });
        await _pump<MonthlyPaymentDraft>(
          tester,
          locale: locale,
          repo: _RefRepo(),
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => MonthlyPaymentDraftCard(
            draft: d,
            onChanged: set,
            now: DateTime(2026, 12, 3),
            sources: const [
              AssistantPaymentSource(account: 'Cash - J', label: 'Cash'),
              AssistantPaymentSource(account: 'Bank - J', label: 'Bank'),
            ],
          ),
        );
        expect(latest.isComplete, isFalse);
        expect(find.byKey(const ValueKey('mp-month')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('mp-pick')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Dokki rent'));
        await tester.pumpAndSettle();
        expect(latest.recurringExpense, 'REXP-1');

        await tester.tap(find.byKey(const ValueKey('mp-account')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bank').last);
        await tester.pumpAndSettle();
        expect(latest.isComplete, isTrue);

        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('mp-amount')),
            matching: find.byType(TextField),
          ),
          '9000',
        );
        await tester.pumpAndSettle();
        final sent = _payload(latest);
        expect(sent['target'], 'recurring');
        expect(sent['recurring_expense'], 'REXP-1');
        expect(sent['paying_account'], 'Bank - J');
        expect(sent['month'], '2026-12');
        expect(sent['amount'], 9000);
        expect(sent['payment_date'], '2026-12-03');
      });

      testWidgets('journey note: pick lead, write note', (tester) async {
        var latest = JourneyNoteDraft.fromJson({
          'reference_text': 'سيجما',
          'entry_date': '2026-12-03',
        });
        await _pump<JourneyNoteDraft>(
          tester,
          locale: locale,
          repo: _RefRepo(),
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => JourneyNoteDraftCard(draft: d, onChanged: set),
        );
        expect(latest.isComplete, isFalse);
        await tester.tap(find.byKey(const ValueKey('jn-party')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sigma Cafe'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('jn-note')),
            matching: find.byType(TextField),
          ),
          'عايزين عينة',
        );
        await tester.pumpAndSettle();
        expect(latest.isComplete, isTrue);
        final sent = _payload(latest);
        expect(sent['reference_doctype'], 'Lead');
        expect(sent['reference_name'], 'CRM-LEAD-9');
        expect(sent['note'], 'عايزين عينة');
        expect(sent['entry_date'], '2026-12-03');
      });

      testWidgets('new lead shows duplicates and edits the name',
          (tester) async {
        var latest = NewLeadDraft.fromJson({
          'lead_name': 'Blue',
          'possible_duplicates': [
            {'name': 'CRM-LEAD-1', 'lead_name': 'Blue Cafe'},
          ],
        });
        await _pump<NewLeadDraft>(
          tester,
          locale: locale,
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => NewLeadDraftCard(draft: d, onChanged: set),
        );
        expect(find.byKey(const ValueKey('lead-dups')), findsOneWidget);
        expect(find.textContaining('CRM-LEAD-1'), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('lead-mobile')),
            matching: find.byType(TextField),
          ),
          '0100',
        );
        await tester.pumpAndSettle();
        final sent = _payload(latest);
        expect(sent['lead_name'], 'Blue');
        expect(sent['mobile_no'], '0100');
      });

      testWidgets('task: pick the assignee', (tester) async {
        var latest = TaskDraft.fromJson({
          'title': 'Count the freezer',
          'assigned_text': 'أحمد',
          'priority': 'Normal',
        });
        await _pump<TaskDraft>(
          tester,
          locale: locale,
          repo: _RefRepo(),
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => TaskDraftCard(draft: d, onChanged: set),
        );
        expect(latest.isComplete, isFalse);
        await tester.tap(find.byKey(const ValueKey('task-assignee')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ahmed'));
        await tester.pumpAndSettle();
        expect(latest.isComplete, isTrue);
        final sent = _payload(latest);
        expect(sent['assigned_to'], 'ahmed@x');
        expect(sent['title'], 'Count the freezer');
      });

      testWidgets('order note: pick the order', (tester) async {
        var latest = OrderNoteDraft.fromJson({
          'invoice_text': '16826',
          'note': 'after 5',
        });
        await _pump<OrderNoteDraft>(
          tester,
          locale: locale,
          repo: _RefRepo(),
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => OrderNoteDraftCard(draft: d, onChanged: set),
        );
        expect(latest.isComplete, isFalse);
        await tester.tap(find.byKey(const ValueKey('on-invoice')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('1 · Mona · 450'));
        await tester.pumpAndSettle();
        expect(latest.isComplete, isTrue);
        expect(_payload(latest)['invoice'], 'ACC-SINV-1');
        expect(_payload(latest)['note'], 'after 5');
      });

      testWidgets('label order: sheets and stock line', (tester) async {
        var latest = LabelOrderDraft.fromJson({
          'label': 'LBL-0042',
          'item_code': 'Mango Large',
          'customer': 'Sigma',
          'qty_sheets': 3,
          'on_hand': 12,
          'per_sheet': 18,
        });
        await _pump<LabelOrderDraft>(
          tester,
          locale: locale,
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => LabelOrderDraftCard(draft: d, onChanged: set),
        );
        expect(find.text('Mango Large · Sigma'), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('lo-sheets')),
            matching: find.byType(TextField),
          ),
          '5',
        );
        await tester.pumpAndSettle();
        final sent = _payload(latest);
        expect(sent['label'], 'LBL-0042');
        expect(sent['qty_sheets'], 5);
      });

      testWidgets('roster change: day off needs a cover shift', (tester) async {
        var latest = RosterChangeDraft.fromJson({
          'action': 'day_off',
          'employee': 'HR-EMP-12',
          'employee_name': 'Belal',
          'date': '2026-12-05',
          'off_type': 'Weekly Off',
          'covered_by': 'HR-EMP-20',
          'covered_by_name': 'Karim',
        });
        await _pump<RosterChangeDraft>(
          tester,
          locale: locale,
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => RosterChangeDraftCard(
            draft: d,
            onChanged: set,
            options: const AssistantRosterOptions(
              shiftTypes: [
                AssistantOption(value: 'Branch Morning', label: 'Morning'),
              ],
              offTypes: [
                AssistantOption(value: 'Weekly Off', label: 'Weekly Off'),
              ],
            ),
          ),
        );
        expect(latest.isComplete, isFalse);
        expect(find.byKey(const ValueKey('rc-cover-shift')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('rc-cover-shift')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Morning').last);
        await tester.pumpAndSettle();
        expect(latest.isComplete, isTrue);
        final sent = _payload(latest);
        expect(sent['action'], 'day_off');
        expect(sent['covered_by'], 'HR-EMP-20');
        expect(sent['cover_shift_type'], 'Branch Morning');
        expect(sent['off_type'], 'Weekly Off');
      });
    });
  }

  testWidgets('month field offers the last three months and the next',
      (tester) async {
    expect(
      AssistantMonthField.monthChoices(DateTime(2026, 1, 15)),
      ['2025-10', '2025-11', '2025-12', '2026-01', '2026-02'],
    );
  });

  testWidgets('business answer renders its label / value rows', (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: AssistantAnswerView(
          result: AssistantInterpretResult.fromJson({
            'request': 'AST-1',
            'kind': 'business_question',
            'status': 'Answered',
            'answer': 'Sales today 12000',
            'rows': [
              {'label': 'Nasr City', 'value': '7000'},
              {'label': 'Total', 'value': '12000'},
            ],
          }),
        ),
      ),
    ));
    expect(find.text('Sales today 12000'), findsOneWidget);
    expect(find.byKey(const ValueKey('answer-value-rows')), findsOneWidget);
    expect(find.text('Nasr City'), findsOneWidget);
    expect(find.text('12000'), findsOneWidget);
  });

  group('screen', () {
    Future<void> pumpScreen(
      WidgetTester tester,
      _ScreenRepo repo,
      FakeSpeech speech,
      FakeSpeakerStore store,
    ) async {
      tester.view.physicalSize = const Size(1080, 3200);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          assistantNotifierProvider.overrideWith(
            (ref) => AssistantNotifier(repo, speech: speech, speakerStore: store),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AssistantScreen(),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('new kind chips show only when allowed; cards are stacked',
        (tester) async {
      final repo = _ScreenRepo();
      final speech = FakeSpeech();
      final store = FakeSpeakerStore();
      await pumpScreen(tester, repo, speech, store);
      final l10n =
          AppLocalizations.of(tester.element(find.byType(AssistantScreen)));
      await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.assistantKindTask), findsOneWidget);
      expect(find.text(l10n.assistantKindBusiness), findsOneWidget);
      expect(find.text(l10n.assistantKindMonthlyPay), findsNothing);
      expect(find.text(l10n.assistantKindRoster), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).last, 'two things');

      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      expect(find.byType(TaskDraftCard), findsOneWidget);
      expect(find.byType(OrderNoteDraftCard), findsOneWidget);
      expect(find.byType(AssistantAnswerView), findsOneWidget);
      expect(find.text(l10n.assistantCardOf(1, 3)), findsOneWidget);
      expect(find.text(l10n.assistantCardOf(2, 3)), findsOneWidget);
      expect(find.text(l10n.assistantCardOf(3, 3)), findsOneWidget);

      // Confirm the first only: the second card is still editable.
      await tester.tap(find.text(l10n.commonConfirm).first);
      await tester.pumpAndSettle();
      expect(repo.confirmCalls, ['AST-1']);
      expect(find.text(l10n.assistantDoneTitle), findsOneWidget);
      expect(find.byType(TaskDraftCard), findsNothing);
      expect(find.byType(OrderNoteDraftCard), findsOneWidget);
      // No "new request" button while a card is still waiting.
      expect(find.text(l10n.assistantNewRequest), findsNothing);

      await tester.tap(find.text(l10n.commonConfirm));
      await tester.pumpAndSettle();
      expect(repo.confirmCalls, ['AST-1', 'AST-2']);
      expect(find.text(l10n.assistantNewRequest), findsWidgets);
    });

    testWidgets('the speaker toggle flips, is remembered and stops speech',
        (tester) async {
      final repo = _ScreenRepo();
      final speech = FakeSpeech();
      final store = FakeSpeakerStore();
      await pumpScreen(tester, repo, speech, store);
      final l10n =
          AppLocalizations.of(tester.element(find.byType(AssistantScreen)));
      expect(find.byIcon(Icons.volume_off_outlined), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('assistant-speaker')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.volume_up), findsOneWidget);
      expect(store.value, isTrue);

      await tester.enterText(find.byType(TextField).last, 'x');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();
      expect(speech.spoken, hasLength(3));

      // Touching a card stops the reading.
      final stops = speech.stops;
      await tester.tap(find.text(l10n.assistantTaskTitle));
      await tester.pump();
      expect(speech.stops, greaterThan(stops));

      await tester.tap(find.byKey(const ValueKey('assistant-speaker')));
      await tester.pumpAndSettle();
      expect(store.value, isFalse);
      expect(find.byTooltip(l10n.assistantSpeakerOff), findsOneWidget);
    });
  });
}

class _ScreenRepo extends MultiRepo {
  @override
  Future<AssistantBootstrap> bootstrap() async => AssistantBootstrap.fromJson({
        'kinds': {
          'expense': true,
          'task': true,
          'order_note': true,
          'business_question': true,
          'monthly_payment': false,
          'roster_change': false,
        },
        'pos_profiles': [
          {'name': 'Nasr City', 'warehouse': 'Nasr City - J'},
        ],
        'today': '2026-12-03',
      });
}
