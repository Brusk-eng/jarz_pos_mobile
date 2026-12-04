import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/presentation/assistant_screen.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/expense_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';
import 'package:jarz_pos/src/features/expenses/models/expense_models.dart';

class _FakeRepo extends AssistantRepository {
  _FakeRepo() : super(Dio());

  final interpretCalls = <Map<String, dynamic>>[];
  final confirmed = <Map<String, dynamic>>[];
  final discarded = <String>[];

  @override
  Future<AssistantBootstrap> bootstrap() async => AssistantBootstrap.fromJson({
        'kinds': {
          'purchase_invoice': true,
          'expense': true,
          'production': false,
          'inventory_count': false,
          'stock_question': true,
        },
        'pos_profiles': [
          {'name': 'Nasr City', 'warehouse': 'Nasr City - J'},
        ],
        'today': '2026-12-03',
        'max_audio_seconds': 120,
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
  }) async {
    interpretCalls.add({'text': text, 'kind': kind, 'pos_profile': posProfile});
    return AssistantInterpretResult.fromJson({
      'request': 'AST-2026-00009',
      'kind': 'expense',
      'transcript': null,
      'warnings': ['Check the amount'],
      'draft': {
        'amount': 80,
        'reason_account': 'Transport - J',
        'reason_label': 'Transport',
        'expense_date': '2026-12-03',
        'pos_profile': 'Nasr City',
        'paying_account': null,
      },
    });
  }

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
      'result_doctype': 'Jarz Expense',
      'result_name': 'EXP-0001',
      'message': 'Expense recorded',
    });
  }

  @override
  Future<void> discard(String request) async => discarded.add(request);
}

void main() {
  testWidgets('text -> expense draft -> confirm -> done (Arabic)',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    final repo = _FakeRepo();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        assistantNotifierProvider
            .overrideWith((ref) => AssistantNotifier(repo)),
        assistantExpenseOptionsProvider.overrideWith(
          (ref) async => ExpenseBootstrap.fromJson({
            'is_manager': false,
            'reasons': [
              {'account': 'Transport - J', 'label': 'Transport'},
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
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AssistantScreen(),
      ),
    ));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(AssistantScreen)),
    );
    // Only allowed kinds: production / count chips are absent.
    await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.assistantKindAuto), findsWidgets);
    expect(find.text(l10n.assistantKindPurchase), findsOneWidget);
    expect(find.text(l10n.assistantKindExpense), findsOneWidget);
    expect(find.text(l10n.assistantKindAsk), findsOneWidget);
    expect(find.text(l10n.assistantKindProduction), findsNothing);
    expect(find.text(l10n.assistantKindCount), findsNothing);

    // Picking a kind in the sheet closes it and sets the mode pill.
    await tester.tap(find.text(l10n.assistantKindExpense));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'دفعت ٨٠ مواصلات');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();

    expect(repo.interpretCalls.single['kind'], 'expense');
    // V4: the branch comes from the note, never from a screen-level picker.
    expect(repo.interpretCalls.single['pos_profile'], isNull);
    expect(find.byKey(const ValueKey('ast-profile-Nasr City')), findsNothing);
    expect(find.text('Check the amount'), findsOneWidget);
    expect(find.byType(ExpenseDraftCard), findsOneWidget);

    await tester.tap(find.text(l10n.commonConfirm));
    await tester.pumpAndSettle();
    expect(repo.confirmed.single['amount'], 80);
    expect(find.text(l10n.assistantDoneTitle), findsOneWidget);
    expect(find.text('Jarz Expense EXP-0001'), findsOneWidget);

    await tester.tap(find.text(l10n.assistantNewRequest).last);
    await tester.pumpAndSettle();
    expect(find.text(l10n.assistantIntro), findsOneWidget);
  });
}
