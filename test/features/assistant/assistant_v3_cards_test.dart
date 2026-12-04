import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/presentation/assistant_screen.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/approval_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/assistant_answer_view.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/assistant_briefing_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/assistant_follow_up_widgets.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/delivery_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/roster_change_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/sales_order_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/undo_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';
import 'package:jarz_pos/src/features/leads/state/my_location_notifier.dart';
import 'package:latlong2/latlong.dart';

class _Repo extends AssistantRepository {
  _Repo() : super(Dio());

  final confirmed = <Map<String, dynamic>>[];
  Map<String, dynamic>? requestJson;

  @override
  Future<List<AssistantRefHit>> searchRefs({
    required String kind,
    String query = '',
    int limit = 20,
  }) async =>
      const [AssistantRefHit(value: 'Customer::CUST-9', label: 'Sara Samir')];

  @override
  Future<AssistantBootstrap> bootstrap() async => AssistantBootstrap.fromJson({
        'kinds': {
          'ask': true,
          'approval': true,
          'undo': true,
          'delivery': false,
          'sales_order': true,
          'production': true,
        },
        'approval_queues': ['expense'],
        'pos_profiles': [
          {'name': 'Nasr City', 'warehouse': 'Nasr City - J'},
        ],
        'today': '2026-12-03',
      });

  @override
  Future<AssistantBriefing> briefing() async => AssistantBriefing.fromJson({
        'say': 'صباح الخير',
        'sections': [
          {
            'title': 'Yesterday sales',
            'rows': [
              {'label': 'Nasr City', 'value': '30,000'},
            ],
          },
        ],
      });

  @override
  Future<AssistantInterpretResult> getRequest(String request) async =>
      AssistantInterpretResult.fromJson(
        requestJson ??
            {
              'request': request,
              'kind': 'undo',
              'status': 'Draft',
              'draft': {
                'original': 'AST-1',
                'undo': 'cancel_expense',
                'effect': 'The expense will be cancelled.',
              },
            },
      );

  @override
  Future<AssistantConfirmResult> confirm({
    required String request,
    required AssistantDraft draft,
  }) async {
    confirmed.add(draft.toJson());
    return AssistantConfirmResult.fromJson({
      'ok': true,
      'request': request,
      'kind': draft.kind,
      'result': {
        'items': [
          {'name': 'EXP-1', 'label': 'Taxi', 'ok': true},
          {'name': 'EXP-2', 'label': 'Gas', 'ok': false, 'error': 'Closed'},
        ],
      },
    });
  }
}

class _FakeLocation extends MyLocationNotifier {
  @override
  Future<void> locate() async {
    state = const MyLocationState(
      status: MyLocationStatus.ready,
      position: LatLng(30.05, 31.23),
      accuracyMetres: 9,
    );
  }
}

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
  tester.view.physicalSize = const Size(1080, 4200);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      if (repo != null) assistantRepositoryProvider.overrideWithValue(repo),
      myLocationProvider.overrideWith(_FakeLocation.new),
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

AppLocalizations _l10n(WidgetTester tester, Type type) =>
    AppLocalizations.of(tester.element(find.byType(type).first));

Map<String, dynamic> _payload(AssistantDraft d) => jsonDecode(
      buildConfirmPayload(request: 'AST-1', draft: d)['draft'] as String,
    ) as Map<String, dynamic>;

Future<void> _pumpScreen(
  WidgetTester tester,
  _Repo repo, {
  String? requestId,
  String locale = 'en',
}) async {
  tester.view.physicalSize = const Size(1080, 4200);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      assistantNotifierProvider.overrideWith((ref) => AssistantNotifier(repo)),
      myLocationProvider.overrideWith(_FakeLocation.new),
    ],
    child: MaterialApp(
      locale: Locale(locale),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AssistantScreen(requestId: requestId),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final locale in ['en', 'ar']) {
    group('Version 3 cards ($locale)', () {
      testWidgets('approval: only ticked items go; reject needs a reason',
          (tester) async {
        var latest = ApprovalDraft.fromJson({
          'action': 'approve',
          'queue': 'expense',
          'items': [
            {'name': 'EXP-1', 'label': 'Taxi', 'amount': 80, 'who': 'Ahmed'},
            {'name': 'EXP-2', 'label': 'Gas', 'amount': 120, 'who': 'Ahmed'},
            {'name': 'EXP-3', 'label': 'Tea', 'amount': 20, 'who': 'Ahmed'},
          ],
        });
        await _pump<ApprovalDraft>(
          tester,
          locale: locale,
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => ApprovalDraftCard(draft: d, onChanged: set),
        );
        final l10n = _l10n(tester, ApprovalDraftCard);

        expect(find.text('Taxi'), findsOneWidget);
        expect(find.text(l10n.assistantApprovalSelectedCount(3, 3)),
            findsOneWidget);
        expect(find.byKey(const ValueKey('ap-reason')), findsNothing);

        await tester.tap(find.byKey(const ValueKey('ap-item-EXP-2')));
        await tester.pump();
        expect(find.text(l10n.assistantApprovalSelectedCount(2, 3)),
            findsOneWidget);
        final wire = _payload(latest);
        expect((wire['items'] as List).map((i) => (i as Map)['name']),
            ['EXP-1', 'EXP-3']);
        expect(latest.isComplete, isTrue);

        // Reject: a reason is required.
        await tester.tap(find.text(l10n.assistantApprovalReject));
        await tester.pumpAndSettle();
        expect(latest.action, 'reject');
        expect(latest.isComplete, isFalse);
        expect(find.text(l10n.assistantApprovalReasonRequired), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('ap-reason')),
            matching: find.byType(TextField),
          ),
          'duplicate',
        );
        await tester.pump();
        expect(latest.isComplete, isTrue);
        final rejected = _payload(latest);
        expect(rejected['action'], 'reject');
        expect(rejected['reason'], 'duplicate');
      });

      testWidgets('undo: the effect is shown and the reason is sent',
          (tester) async {
        var latest = UndoDraft.fromJson({
          'original': 'AST-4',
          'label': 'Taxi 80',
          'result_name': 'EXP-7',
          'undo': 'cancel_expense',
          'effect': 'The expense EXP-7 will be cancelled.',
        });
        await _pump<UndoDraft>(
          tester,
          locale: locale,
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => UndoDraftCard(draft: d, onChanged: set),
        );
        expect(find.text('The expense EXP-7 will be cancelled.'),
            findsOneWidget);
        expect(find.byKey(const ValueKey('undo-effect')), findsOneWidget);
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('undo-reason')),
            matching: find.byType(TextField),
          ),
          'wrong day',
        );
        await tester.pump();
        final wire = _payload(latest);
        expect(wire['undo'], 'cancel_expense');
        expect(wire['original'], 'AST-4');
        expect(wire['reason'], 'wrong day');
      });

      testWidgets('delivery: amount, mismatch warning and attached location',
          (tester) async {
        var latest = DeliveryDraft.fromJson({
          'invoice': 'ACC-SINV-2026-16826',
          'invoice_label': '16826 · Mona',
          'collected_amount': 450,
          'outstanding': 500,
        });
        await _pump<DeliveryDraft>(
          tester,
          locale: locale,
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => DeliveryDraftCard(draft: d, onChanged: set),
        );
        final l10n = _l10n(tester, DeliveryDraftCard);
        expect(find.text('16826 · Mona'), findsOneWidget);
        expect(find.text(l10n.assistantDeliveryAmountDiffers), findsOneWidget);

        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('dl-collected')),
            matching: find.byType(TextField),
          ),
          '500',
        );
        await tester.pump();
        expect(latest.collectedAmount, 500);
        expect(find.text(l10n.assistantDeliveryAmountDiffers), findsNothing);

        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('dl-recipient')),
            matching: find.byType(TextField),
          ),
          'Mona',
        );
        await tester.pump();
        expect(_payload(latest).containsKey('latitude'), isFalse);

        await tester.tap(find.byKey(const ValueKey('dl-location')));
        await tester.pumpAndSettle();
        expect(find.text(l10n.assistantDeliveryLocationAttached),
            findsOneWidget);
        final wire = _payload(latest);
        expect(wire['latitude'], 30.05);
        expect(wire['longitude'], 31.23);
        expect(wire['accuracy_m'], 9);
        expect(wire['collected_amount'], 500);
        expect(wire['recipient_name'], 'Mona');

        await tester.tap(find.byKey(const ValueKey('dl-location-clear')));
        await tester.pumpAndSettle();
        expect(_payload(latest).containsKey('latitude'), isFalse);
      });

      testWidgets('sales order: lines, total, pickup, payment, customer',
          (tester) async {
        var latest = SalesOrderDraft.fromJson({
          'customer_text': 'سارة',
          'pos_profile': 'Nasr City',
          'lines': [
            {
              'source_text': 'تيراميسو',
              'item_code': 'TIR-M',
              'item_name': 'Tiramisu Medium',
              'qty': 2,
              'rate': 150,
              'confidence': 'high',
            },
            {
              'source_text': 'لوتس',
              'item_code': null,
              'qty': 1,
              'confidence': 'low',
            },
          ],
          'delivery_datetime': '2026-12-04 17:00:00',
          'pickup': 0,
          'payment_type': 'cash',
        });
        await _pump<SalesOrderDraft>(
          tester,
          locale: locale,
          repo: _Repo(),
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => SalesOrderDraftCard(draft: d, onChanged: set),
        );
        final l10n = _l10n(tester, SalesOrderDraftCard);

        expect(find.text('Tiramisu Medium'), findsOneWidget);
        expect(find.byKey(const ValueKey('so-total')), findsOneWidget);
        expect(tester.widget<Text>(find.byKey(const ValueKey('so-total'))).data,
            '300.00');
        // The rate is text, not an input.
        expect(find.textContaining('150.00'), findsOneWidget);
        // Not complete: no customer, one unmatched line, no address warning.
        expect(latest.isComplete, isFalse);
        expect(find.byKey(const ValueKey('so-no-address')), findsOneWidget);

        // Customer picker (the "Doctype::name" form keeps the name).
        await tester.tap(find.byKey(const ValueKey('so-customer')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sara Samir'));
        await tester.pumpAndSettle();
        expect(latest.customer, 'CUST-9');
        expect(latest.customerLabel, 'Sara Samir');

        // Quantity edit moves the total.
        final qty = find.descendant(
          of: find.byKey(ValueKey('so-qty-${latest.lines.first.id}')),
          matching: find.byType(TextField),
        );
        await tester.enterText(qty, '3');
        await tester.pump();
        expect(latest.total, 450);

        // Pickup removes the address warning; online payment is kept.
        await tester.tap(find.byKey(const ValueKey('so-pickup')));
        await tester.pumpAndSettle();
        expect(latest.pickup, isTrue);
        expect(find.byKey(const ValueKey('so-no-address')), findsNothing);
        await tester.tap(find.text(l10n.assistantPayOnline));
        await tester.pumpAndSettle();

        // Drop the unmatched line: now complete.
        final bad = latest.lines.last;
        latest = latest.copyWith(
          lines: [for (final l in latest.lines) if (l.id != bad.id) l],
        );
        final wire = _payload(latest);
        expect(latest.isComplete, isTrue);
        expect(wire['customer'], 'CUST-9');
        expect(wire['pickup'], 1);
        expect(wire['payment_type'], 'online');
        expect(wire['total'], 450);
        expect((wire['lines'] as List).single['qty'], 3);
        expect(wire['delivery_datetime'], '2026-12-04 17:00:00');
      });

      testWidgets('roster: weekly switch and the preview', (tester) async {
        var latest = RosterChangeDraft.fromJson({
          'action': 'day_off',
          'employee': 'HR-EMP-1',
          'employee_name': 'Belal',
          'date': '2026-12-04',
          'off_type': 'Weekly Off',
        });
        await _pump<RosterChangeDraft>(
          tester,
          locale: locale,
          initial: latest,
          probe: (d) => latest = d,
          build: (d, set) => RosterChangeDraftCard(
            draft: d,
            onChanged: set,
            preview: 'Belal off every Friday (12 days)',
          ),
        );
        // The preview waits for the switch.
        expect(find.byKey(const ValueKey('rc-preview')), findsNothing);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('rc-weekly')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const ValueKey('rc-weekly')));
        await tester.pumpAndSettle();
        expect(latest.repeatWeekly, isTrue);
        expect(find.text('Belal off every Friday (12 days)'), findsOneWidget);
        expect(_payload(latest)['repeat_weekly'], true);
      });

      testWidgets('answer view: rows and the "how I worked it out" fold',
          (tester) async {
        final result = AssistantInterpretResult.fromJson({
          'request': 'AST-9',
          'kind': 'ask',
          'status': 'Answered',
          'answer': '12.5 kg mango',
          'rows': [
            {'label': 'Mango', 'value': '12.5 kg'},
          ],
          'tools': [
            {'name': 'calculate', 'summary': '0.25 * 50 = 12.5'},
          ],
        });
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.75;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: AssistantAnswerView(result: result)),
        ));
        await tester.pumpAndSettle();
        final l10n = _l10n(tester, AssistantAnswerView);
        expect(find.text('12.5 kg mango'), findsOneWidget);
        expect(find.text('12.5 kg'), findsOneWidget);
        expect(find.text('0.25 * 50 = 12.5'), findsNothing);
        await tester.tap(find.text(l10n.assistantHowIWorkedItOut));
        await tester.pumpAndSettle();
        expect(find.text('0.25 * 50 = 12.5'), findsOneWidget);
      });

      testWidgets('ask-back box and the edit-by-voice button', (tester) async {
        var taps = 0;
        await tester.pumpWidget(MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(
              children: [
                AssistantAskBackBox(
                  question: 'أي فرع؟',
                  recording: false,
                  enabled: true,
                  onTap: () => taps++,
                ),
                AssistantEditByVoiceButton(
                  recording: true,
                  enabled: true,
                  onTap: () => taps += 10,
                ),
              ],
            ),
          ),
        ));
        final l10n = _l10n(tester, AssistantAskBackBox);
        expect(find.text('أي فرع؟'), findsOneWidget);
        expect(find.text(l10n.assistantAskBackAnswer), findsOneWidget);
        expect(find.text(l10n.assistantEditByVoiceStop), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('ask-back-mic')));
        await tester.tap(find.text(l10n.assistantEditByVoiceStop));
        expect(taps, 11);
      });

      testWidgets('briefing card lists the sections', (tester) async {
        var closed = false;
        await tester.pumpWidget(MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: AssistantBriefingCard(
              briefing: AssistantBriefing.fromJson({
                'sections': [
                  {
                    'title': 'Yesterday',
                    'rows': [
                      {'label': 'Dokki', 'value': '22,000'},
                    ],
                  },
                ],
              }),
              onClose: () => closed = true,
            ),
          ),
        ));
        expect(find.text('Yesterday'), findsOneWidget);
        expect(find.text('22,000'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('briefing-close')));
        expect(closed, isTrue);
      });
    });
  }

  group('Version 3 screen', () {
    testWidgets('chips for the new kinds, briefing chip shows the sections',
        (tester) async {
      await _pumpScreen(tester, _Repo());
      final l10n = _l10n(tester, AssistantScreen);
      await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.assistantKindAskAnything), findsOneWidget);
      expect(find.text(l10n.assistantKindApproval), findsOneWidget);
      expect(find.text(l10n.assistantKindUndo), findsOneWidget);
      expect(find.text(l10n.assistantKindSalesOrder), findsOneWidget);
      expect(find.text(l10n.assistantKindDelivery), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('assistant-briefing')));
      await tester.pumpAndSettle();
      expect(find.byType(AssistantBriefingCard), findsOneWidget);
      expect(find.text('Yesterday sales'), findsOneWidget);
      expect(find.text('30,000'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('briefing-close')));
      await tester.pumpAndSettle();
      expect(find.byType(AssistantBriefingCard), findsNothing);
    });

    testWidgets('deep link opens the request; undo has a red confirm',
        (tester) async {
      final repo = _Repo();
      await _pumpScreen(tester, repo, requestId: 'AST-2026-00042');
      final l10n = _l10n(tester, AssistantScreen);
      expect(find.byType(UndoDraftCard), findsOneWidget);
      expect(find.text('The expense will be cancelled.'), findsOneWidget);
      // Edit by voice is on the draft card.
      expect(find.byKey(const ValueKey('edit-voice-0')), findsOneWidget);
      final confirm = tester.widget<FilledButton>(
        find.byKey(const ValueKey('confirm-0')),
      );
      expect(confirm.style?.backgroundColor?.resolve({}),
          Colors.red.shade700);
      expect(find.text(l10n.assistantUndoConfirm), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('confirm-0')));
      await tester.pumpAndSettle();
      expect(repo.confirmed.single['undo'], 'cancel_expense');
      // The per-item result lines of the confirm.
      expect(find.byKey(const ValueKey('item-result-EXP-1')), findsOneWidget);
      expect(find.textContaining('Closed'), findsOneWidget);
    });

    testWidgets('an ask-back question shows under its card with a big mic',
        (tester) async {
      final repo = _Repo()
        ..requestJson = {
          'request': 'AST-3',
          'kind': 'production',
          'status': 'Draft',
          'ask_back': 'كام كيلو؟',
          'draft': {
            'lines': [
              {'item_code': 'MANGO', 'item_name': 'Mango', 'qty': 0},
            ],
          },
        };
      await _pumpScreen(tester, repo, requestId: 'AST-3');
      expect(find.text('كام كيلو؟'), findsOneWidget);
      expect(find.byKey(const ValueKey('ask-back-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ask-back-mic')), findsOneWidget);
      expect(find.byKey(const ValueKey('edit-voice-0')), findsOneWidget);
    });
  });
}
