import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/assistant_owner_loan_choices.dart';

void main() {
  group('owner-loan payment options on drafts', () {
    test('PurchaseDraft should keep owner_loan:short and write it back', () {
      final d = PurchaseDraft.fromJson({
        'supplier': 'SUP-1',
        'is_paid': 1,
        'payment_option': 'owner_loan:short',
        'lines': [],
      });

      expect(d.paymentOption, 'owner_loan:short');
      expect(d.toJson()['payment_option'], 'owner_loan:short');
    });

    test('PurchaseDraft should keep owner_loan:long and still drop unknown values', () {
      expect(
        PurchaseDraft.fromJson({'is_paid': 1, 'payment_option': 'OWNER_LOAN:LONG'})
            .paymentOption,
        'owner_loan:long',
      );
      expect(
        PurchaseDraft.fromJson({'is_paid': 1, 'payment_option': 'owner_loan:forever'})
            .paymentOption,
        isNull,
      );
    });

    test('SupplierPaymentDraft should accept an owner-loan option as complete', () {
      final d = SupplierPaymentDraft.fromJson({
        'supplier': 'SUP-1',
        'amount': 100,
        'payment_option': 'owner_loan:long',
      });

      expect(d.paymentOption, 'owner_loan:long');
      expect(d.isComplete, isTrue);
      expect(d.toJson()['payment_option'], 'owner_loan:long');
    });

    test('AssistantBootstrap should read owner_loan_options and default to none', () {
      final withOptions = AssistantBootstrap.fromJson({
        'kinds': {'purchase_invoice': true},
        'pos_profiles': [],
        'owner_loan_options': [
          {'value': 'owner_loan:short', 'label_en': 'Paid by Abdelrahman - short term', 'balance': 10},
          {'value': 'owner_loan:long'},
          {'value': 'nonsense'},
        ],
      });
      final without = AssistantBootstrap.fromJson({'kinds': {}, 'pos_profiles': []});

      expect(withOptions.ownerLoanOptions.map((o) => o.value),
          ['owner_loan:short', 'owner_loan:long']);
      expect(withOptions.ownerLoanOptions.first.balance, 10);
      expect(without.ownerLoanOptions, isEmpty);
    });
  });

  group('AssistantOwnerLoanChoices', () {
    Widget host(Widget child, {String locale = 'en'}) => MaterialApp(
          locale: Locale(locale),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: child),
        );

    const options = [
      AssistantOwnerLoanOption(
        value: 'owner_loan:short',
        labelEn: 'Paid by Abdelrahman - short term',
        labelAr: 'دفعها عبدالرحمن - قصير الأجل',
        balance: 250,
      ),
      AssistantOwnerLoanOption(value: 'owner_loan:long'),
    ];

    testWidgets('should render nothing without options', (tester) async {
      await tester.pumpWidget(host(AssistantOwnerLoanChoices(
        options: const [],
        selected: null,
        enabled: true,
        onChanged: (_) {},
      )));

      expect(find.byType(ChoiceChip), findsNothing);
    });

    testWidgets('should show both chips and report the picked value', (tester) async {
      String? picked;
      await tester.pumpWidget(host(AssistantOwnerLoanChoices(
        options: options,
        selected: null,
        enabled: true,
        onChanged: (v) => picked = v,
      )));

      expect(find.byType(ChoiceChip), findsNWidgets(2));
      expect(find.textContaining('Paid by Abdelrahman - short term'), findsOneWidget);
      expect(find.textContaining('owed:'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('assistant-owner_loan:long')));
      await tester.pump();

      expect(picked, 'owner_loan:long');
    });

    testWidgets('should clear when the selected chip is tapped again', (tester) async {
      String? picked = 'unset';
      await tester.pumpWidget(host(AssistantOwnerLoanChoices(
        options: options,
        selected: 'owner_loan:short',
        enabled: true,
        onChanged: (v) => picked = v,
      )));

      await tester.tap(find.byKey(const ValueKey('assistant-owner_loan:short')));
      await tester.pump();

      expect(picked, isNull);
    });

    testWidgets('should use the Arabic label in Arabic', (tester) async {
      await tester.pumpWidget(host(
        locale: 'ar',
        AssistantOwnerLoanChoices(
          options: options,
          selected: null,
          enabled: true,
          onChanged: (_) {},
        ),
      ));

      expect(find.textContaining('دفعها عبدالرحمن - قصير الأجل'), findsOneWidget);
    });
  });
}
