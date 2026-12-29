import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/pos/data/repositories/pos_repository.dart';
import 'package:jarz_pos/src/features/pos/presentation/dialogs/large_reduction_dialog.dart';

void main() {
  Future<List<bool>> open(WidgetTester tester, String language) async {
    final answers = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: Locale(language),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers.add(
              await confirmLargeReductionDialog(
                context,
                refusal: const AmendmentRejectedException(
                  'x',
                  canConfirm: true,
                  sourceGrandTotal: 1320,
                  submittedTotal: 600,
                ),
                cartItems: const [
                  {'item_name': 'Jarz Sweet Six', 'quantity': 1},
                ],
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return answers;
  }

  testWidgets('shows both totals and the new order, and yes confirms', (
    tester,
  ) async {
    final answers = await open(tester, 'en');
    expect(find.textContaining('1320 EGP'), findsOneWidget);
    expect(find.textContaining('600 EGP'), findsOneWidget);
    expect(find.text('1 × Jarz Sweet Six'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('large-reduction-confirm')));
    await tester.pumpAndSettle();
    expect(answers, [true]);
  });

  testWidgets('Arabic, and closing it means no', (tester) async {
    final answers = await open(tester, 'ar');
    expect(find.text('متأكد؟'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(answers, [false]);
  });
}
