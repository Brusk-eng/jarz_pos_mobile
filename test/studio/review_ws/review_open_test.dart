import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'review_ws_test_utils.dart';

Future<void> _key(WidgetTester t, LogicalKeyboardKey k) async {
  await t.sendKeyEvent(k);
  await t.pumpAndSettle();
}

/// Every version enters Review; Approve waits for a final sell verdict.
void main() {
  const first = 'PC-00163-v2';
  group('unjudged version', () {
    testWidgets('queue row and decision column say Not judged yet', (t) async {
      final api = ReviewTestApi(unjudged: {first});
      await pumpReview(t, api: api);
      expect(
        find.byKey(const ValueKey('rv-not-judged-$first')),
        findsOneWidget,
      );
      expect(find.text('Not judged yet'), findsWidgets);
      expect(find.text('Sell 4.2'), findsNWidgets(2));
    });

    testWidgets('Approve is disabled with the reason; A does nothing', (
      t,
    ) async {
      final api = ReviewTestApi(unjudged: {first});
      await pumpReview(t, api: api);
      final btn = t.widget<FilledButton>(
        find.byKey(const ValueKey('rv-approve')),
      );
      expect(btn.onPressed, isNull);
      expect(find.text('Waiting for the sell judge'), findsOneWidget);
      await _key(t, LogicalKeyboardKey.keyA);
      expect(api.of('versions.approve'), isEmpty);
      expect(api.of('calendar.post_approve_all'), isEmpty);
      expect(find.text('Waiting for the sell judge'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('Send back still works', (t) async {
      final api = ReviewTestApi(unjudged: {first});
      await pumpReview(t, api: api);
      await _key(t, LogicalKeyboardKey.keyF);
      await t.enterText(find.byType(TextField).last, 'Rough cut, redo');
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Send back').last);
      await t.pumpAndSettle();
      expect(api.of('versions.fix'), hasLength(1));
    });

    testWidgets('Arabic label', (t) async {
      final api = ReviewTestApi(unjudged: {first});
      await pumpReview(t, api: api, locale: 'ar');
      expect(find.text('لسه متقيمش'), findsWidgets);
    });
  });

  testWidgets('judged with no problems: Approve is enabled', (t) async {
    final api = ReviewTestApi();
    await pumpReview(t, api: api);
    final btn = t.widget<FilledButton>(
      find.byKey(const ValueKey('rv-approve')),
    );
    expect(btn.onPressed, isNotNull);
    expect(find.text('Not judged yet'), findsNothing);
    expect(find.byKey(const ValueKey('rv-approve-problem')), findsNothing);
  });
}
