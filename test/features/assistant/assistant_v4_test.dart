import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/presentation/assistant_screen.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/cash_transfer_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/purchase_request_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';

const _accounts = [
  AssistantCashAccount(
    account: 'Cash - Nasr',
    label: 'Nasr City drawer',
    balance: 8000,
  ),
  AssistantCashAccount(account: 'Bank - J', label: 'Bank', balance: 120000),
  AssistantCashAccount(
    account: 'Safe - F',
    label: 'Factory safe',
    balance: 500,
  ),
];

Map<String, dynamic> _transferJson({
  String? from = 'Cash - Nasr',
  String? to = 'Bank - J',
  num amount = 5000,
}) => {
  'from_account': from,
  'from_label': from == null ? null : 'Nasr City drawer',
  'from_balance': 8000,
  'to_account': to,
  'to_label': to == null ? null : 'Bank',
  'to_balance': 120000,
  'amount': amount,
  'posting_date': '2026-12-03',
  'remark': 'weekly deposit',
};

class _Repo extends AssistantRepository {
  _Repo() : super(Dio());

  final calls = <Map<String, dynamic>>[];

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
    calls.add({
      'text': text,
      'kind': kind,
      'pos_profile': posProfile,
      'follow_up_of': followUpOf,
    });
    return AssistantInterpretResult.fromJson({
      'request': 'AST-${calls.length}',
      'kind': 'cash_transfer',
      'draft': _transferJson(),
    });
  }

  @override
  Future<AssistantBootstrap> bootstrap() async => AssistantBootstrap.fromJson({
    'kinds': {'cash_transfer': true, 'expense': true},
    'pos_profiles': [
      {'name': 'Nasr City', 'warehouse': 'Nasr City - J'},
      {'name': 'Dokki', 'warehouse': 'Dokki - J'},
    ],
    'cash_accounts': [
      {'account': 'Cash - Nasr', 'label': 'Nasr City drawer', 'balance': 8000},
      {'account': 'Bank - J', 'label': 'Bank', 'balance': 120000},
    ],
    'today': '2026-12-03',
  });
}

Widget _app(
  Widget child, {
  String locale = 'en',
  List<Override> overrides = const [],
}) => ProviderScope(
  overrides: overrides,
  child: MaterialApp(
    locale: Locale(locale),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  group('models', () {
    test('bootstrap reads cash_accounts and the cash_transfer kind', () {
      final boot = AssistantBootstrap.fromJson({
        'kinds': {'cash_transfer': true, 'expense': false},
        'pos_profiles': const [],
        'cash_accounts': [
          {
            'account': 'Cash - Nasr',
            'label': 'Nasr City drawer',
            'balance': '8000.5',
          },
          {'account': 'Bank - J'},
          {'label': 'no account'},
        ],
      });
      expect(boot.allowedKinds, [AssistantKind.cashTransfer]);
      expect(boot.cashAccounts.map((a) => a.account), [
        'Cash - Nasr',
        'Bank - J',
      ]);
      expect(boot.cashAccounts.first.balance, 8000.5);
      expect(boot.cashAccounts.last.label, 'Bank - J');
      expect(boot.cashAccounts.last.balance, isNull);
    });

    test('an older server sends no cash_accounts', () {
      final boot = AssistantBootstrap.fromJson({
        'kinds': {'expense': true},
        'pos_profiles': const [],
      });
      expect(boot.cashAccounts, isEmpty);
      expect(boot.allowedKinds, isNot(contains(AssistantKind.cashTransfer)));
    });

    test('cash_transfer draft parses and round-trips', () {
      final draft = AssistantDraft.fromJson('cash_transfer', _transferJson());
      expect(draft, isA<CashTransferDraft>());
      final d = draft! as CashTransferDraft;
      expect(d.fromAccount, 'Cash - Nasr');
      expect(d.fromBalance, 8000);
      expect(d.toLabel, 'Bank');
      expect(d.amount, 5000);
      expect(d.postingDate, '2026-12-03');
      expect(d.remark, 'weekly deposit');
      expect(d.isComplete, isTrue);
      expect(d.toJson(), _transferJson());
    });

    test('completeness: both sides, different, amount above zero', () {
      CashTransferDraft of(Map<String, dynamic> j) =>
          CashTransferDraft.fromJson(j);
      expect(of(_transferJson()).isComplete, isTrue);
      expect(of(_transferJson(from: null)).isComplete, isFalse);
      expect(of(_transferJson(to: null)).isComplete, isFalse);
      expect(of(_transferJson(amount: 0)).isComplete, isFalse);
      final same = of(_transferJson(to: 'Cash - Nasr'));
      expect(same.sameAccount, isTrue);
      expect(same.isComplete, isFalse);
    });

    test('exceedsBalance warns but does not block', () {
      final d = CashTransferDraft.fromJson(_transferJson(amount: 9000));
      expect(d.exceedsBalance, isTrue);
      expect(d.isComplete, isTrue);
    });

    test('purchase_request keeps pos_profile and can change it', () {
      final d = PurchaseRequestDraft.fromJson({
        'pos_profile': 'Dokki',
        'lines': const [],
      });
      expect(d.posProfile, 'Dokki');
      expect(d.copyWith(note: 'x').posProfile, 'Dokki');
      final moved = d.copyWith(posProfile: 'Nasr City');
      expect(moved.posProfile, 'Nasr City');
      expect(moved.toJson()['pos_profile'], 'Nasr City');
    });
  });

  group('cash transfer card', () {
    for (final locale in ['en', 'ar']) {
      testWidgets('renders both sides with balances ($locale)', (tester) async {
        await tester.pumpWidget(
          _app(
            CashTransferDraftCard(
              draft: CashTransferDraft.fromJson(_transferJson()),
              accounts: _accounts,
              onChanged: (_) {},
            ),
            locale: locale,
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(CashTransferDraftCard)),
        );
        expect(find.text(l10n.assistantFromAccountLabel), findsOneWidget);
        expect(find.text(l10n.assistantToAccountLabel), findsOneWidget);
        expect(
          find.text(l10n.assistantAccountBalance('8,000.00')),
          findsOneWidget,
        );
        expect(
          find.text(l10n.assistantAccountBalance('120,000.00')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('ct-exceeds')), findsNothing);
        expect(find.byKey(const ValueKey('ct-same')), findsNothing);
      });
    }

    testWidgets('the draft balance wins until another account is picked', (
      tester,
    ) async {
      var draft = CashTransferDraft.fromJson(_transferJson());
      // The list is older than the draft: it says 8000, the draft says 7000.
      final json = _transferJson()..['from_balance'] = 7000;
      draft = CashTransferDraft.fromJson(json);
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => CashTransferDraftCard(
              draft: draft,
              accounts: _accounts,
              onChanged: (d) => setState(() => draft = d),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(CashTransferDraftCard)),
      );
      expect(
        find.text(l10n.assistantAccountBalance('7,000.00')),
        findsOneWidget,
      );
      expect(find.text(l10n.assistantAccountBalance('8,000.00')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('ct-from')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Factory safe').last);
      await tester.pumpAndSettle();
      expect(find.text(l10n.assistantAccountBalance('500.00')), findsOneWidget);
    });

    testWidgets('picking an account changes the draft', (tester) async {
      var draft = CashTransferDraft.fromJson(_transferJson());
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => CashTransferDraftCard(
              draft: draft,
              accounts: _accounts,
              onChanged: (d) => setState(() => draft = d),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ct-to')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Factory safe').last);
      await tester.pumpAndSettle();

      expect(draft.toAccount, 'Safe - F');
      expect(draft.toLabel, 'Factory safe');
      expect(draft.toBalance, 500);
      expect(draft.fromAccount, 'Cash - Nasr');
      expect(draft.amount, 5000);
      expect(draft.toJson()['to_account'], 'Safe - F');
    });

    testWidgets('same account and over-balance show their warnings', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          CashTransferDraftCard(
            draft: CashTransferDraft.fromJson(
              _transferJson(to: 'Cash - Nasr', amount: 9000),
            ),
            accounts: _accounts,
            onChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ct-same')), findsOneWidget);
      expect(find.byKey(const ValueKey('ct-exceeds')), findsOneWidget);
    });

    testWidgets('Confirm on the screen follows isComplete', (tester) async {
      tester.view.physicalSize = const Size(1080, 4200);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final repo = _Repo();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assistantNotifierProvider.overrideWith(
              (ref) => AssistantNotifier(repo),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AssistantScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = AppLocalizations.of(
        tester.element(find.byType(AssistantScreen)),
      );
      // The chip is offered, and the old top branch dropdown is gone.
      await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.assistantKindCashTransfer), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ast-profile-Nasr City')), findsNothing);
      expect(find.text(l10n.assistantBranchLabel), findsNothing);

      await tester.enterText(find.byType(TextField).last, 'move cash');

      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      expect(find.byType(CashTransferDraftCard), findsOneWidget);
      FilledButton confirm() =>
          tester.widget<FilledButton>(find.byKey(const ValueKey('confirm-0')));
      expect(confirm().onPressed, isNotNull);

      // Same account on both sides: Confirm switches off.
      await tester.tap(find.byKey(const ValueKey('ct-to')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Nasr City drawer').last);
      await tester.pumpAndSettle();
      expect(confirm().onPressed, isNull);
    });
  });

  group('purchase request branch picker', () {
    testWidgets('lists the branches and changes pos_profile', (tester) async {
      var draft = PurchaseRequestDraft.fromJson({
        'pos_profile': 'Nasr City',
        'lines': const [],
      });
      await tester.pumpWidget(
        _app(
          StatefulBuilder(
            builder: (context, setState) => PurchaseRequestDraftCard(
              draft: draft,
              posProfiles: const [
                AssistantPosProfile(
                  name: 'Nasr City',
                  warehouse: 'Nasr City - J',
                ),
                AssistantPosProfile(name: 'Dokki', warehouse: 'Dokki - J'),
              ],
              onChanged: (d) => setState(() => draft = d),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pr-branch')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('pr-branch')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dokki').last);
      await tester.pumpAndSettle();
      expect(draft.posProfile, 'Dokki');
    });

    testWidgets('no picker when the server sent no branches', (tester) async {
      await tester.pumpWidget(
        _app(
          PurchaseRequestDraftCard(
            draft: PurchaseRequestDraft.fromJson({'lines': const []}),
            onChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pr-branch')), findsNothing);
    });
  });

  group('notifier', () {
    test('interpret and follow-ups no longer send pos_profile', () async {
      final repo = _Repo();
      final notifier = AssistantNotifier(repo);
      addTearDown(notifier.dispose);
      await notifier.loadBootstrap();
      await notifier.sendText('move 5000 to the bank');
      expect(repo.calls.single['pos_profile'], isNull);
      expect(notifier.state.cards.single.draft, isA<CashTransferDraft>());

      await notifier.sendFollowUpText(0, 'from Nasr City');
      expect(repo.calls.last['follow_up_of'], 'AST-1');
      expect(repo.calls.last['pos_profile'], isNull);
    });
  });
}
