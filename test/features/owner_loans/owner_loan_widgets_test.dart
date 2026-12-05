import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/owner_loans/data/owner_loans_repository.dart';
import 'package:jarz_pos/src/features/owner_loans/models/owner_loan_models.dart';
import 'package:jarz_pos/src/features/owner_loans/presentation/widgets/owner_loan_action_dialog.dart';
import 'package:jarz_pos/src/features/owner_loans/presentation/widgets/owner_loan_payment_options.dart';

import 'fake_owner_loans_repository.dart';

Widget _app(Widget child, {String locale = 'en', FakeOwnerLoansRepository? repo}) {
  return ProviderScope(
    overrides: [
      if (repo != null) ownerLoansRepositoryProvider.overrideWithValue(repo),
    ],
    child: MaterialApp(
      locale: Locale(locale),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
}

void main() {
  group('OwnerLoanPaymentChoices', () {
    final choices =
        OwnerLoanPaymentChoices.fromOverview(fakeOwnerLoanOverview(short: 500, long: 2000));

    testWidgets('should show lender name, term and "owed" for each option', (tester) async {
      await tester.pumpWidget(_app(
        Builder(
          builder: (context) => RadioGroup<String>(
            groupValue: 'owner_loan:short',
            onChanged: (_) {},
            child: Column(children: choices.radioTiles(context)),
          ),
        ),
      ));

      expect(find.text('Paid by Abdelrahman - Short term'), findsOneWidget);
      expect(find.text('Paid by Abdelrahman - Long term'), findsOneWidget);
      expect(find.textContaining('owed:'), findsNWidgets(2));
      expect(find.textContaining('Not enough'), findsNothing);
      expect(find.byType(RadioListTile<String>), findsNWidgets(2));
    });

    testWidgets('should use the Arabic lender name and terms in Arabic', (tester) async {
      await tester.pumpWidget(_app(
        locale: 'ar',
        Builder(
          builder: (context) => RadioGroup<String>(
            groupValue: 'owner_loan:long',
            onChanged: (_) {},
            child: Column(children: choices.radioTiles(context)),
          ),
        ),
      ));

      expect(find.text('دفعها عبدالرحمن - قصير الأجل'), findsOneWidget);
      expect(find.text('دفعها عبدالرحمن - طويل الأجل'), findsOneWidget);
    });

    test('should offer nothing to a non-recorder', () {
      final none = OwnerLoanPaymentChoices.fromOverview(null);

      expect(none.isEmpty, isTrue);
      expect(
        OwnerLoanPaymentChoices.fromOverview(OwnerLoanOverview.empty).isEmpty,
        isTrue,
      );
    });
  });

  group('OwnerLoanActionDialog', () {
    testWidgets('should refuse a repayment above the term balance and send nothing',
        (tester) async {
      final repo = FakeOwnerLoansRepository();
      await tester.pumpWidget(_app(
        repo: repo,
        OwnerLoanActionDialog(
          action: OwnerLoanAction.repay,
          overview: fakeOwnerLoanOverview(short: 500, long: 2000),
        ),
      ));

      await tester.enterText(find.byKey(const ValueKey('owner-loan-amount')), '900');
      await tester.tap(find.widgetWithText(FilledButton, 'Pay back'));
      await tester.pump();

      expect(find.textContaining('cannot exceed what is owed'), findsOneWidget);
      expect(repo.calls, isEmpty);
    });

    testWidgets('should repay the chosen term from the chosen account', (tester) async {
      final repo = FakeOwnerLoansRepository();
      await tester.pumpWidget(_app(
        repo: repo,
        OwnerLoanActionDialog(
          action: OwnerLoanAction.repay,
          overview: fakeOwnerLoanOverview(short: 500, long: 2000),
        ),
      ));

      await tester.enterText(find.byKey(const ValueKey('owner-loan-amount')), '200');
      await tester.tap(find.widgetWithText(FilledButton, 'Pay back'));
      await tester.pumpAndSettle();

      expect(repo.calls, ['repay:200.0:short:Cash - J']);
    });

    testWidgets('should not cap a deposit by the owed balance', (tester) async {
      final repo = FakeOwnerLoansRepository();
      await tester.pumpWidget(_app(
        repo: repo,
        OwnerLoanActionDialog(
          action: OwnerLoanAction.deposit,
          overview: fakeOwnerLoanOverview(short: 0, long: 0),
        ),
      ));

      await tester.enterText(find.byKey(const ValueKey('owner-loan-amount')), '5000');
      await tester.tap(find.widgetWithText(FilledButton, 'Add money'));
      await tester.pumpAndSettle();

      expect(repo.calls, ['deposit:5000.0:short:Cash - J']);
    });
  });
}
