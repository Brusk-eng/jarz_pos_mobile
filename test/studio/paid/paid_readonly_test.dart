import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';
import 'package:jarz_pos/src/studio/data/models/studio_enums.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/features/paid/state/paid_results_state.dart';

import '../helpers.dart';

/// Founder focus (10 Dec 2026): Ali runs paid, the founder reads results.
/// The founder sees rounds and ads with spend, purchases, cost per purchase,
/// the outcome and the piece, and no button that changes anything.
void main() {
  group('the founder reads paid, with no action', () {
    testWidgets('More > Paid is the results view, not the overview', (
      tester,
    ) async {
      usePhone(tester, height: 2600);
      final c = await pumpStudio(tester, role: 'founder');
      await goTo(tester, c, '/more/paid');
      expect(find.byKey(const ValueKey('paid-results')), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-overview')), findsNothing);
      // Each ad: the piece it is, how it ended, and the numbers.
      expect(find.byKey(const ValueKey('paid-ad-AD-00013')), findsWidgets);
      expect(find.text('Aya: come hear my experience'), findsWidgets);
      expect(find.text('Running'), findsWidgets);
      expect(find.text('Winner'), findsWidgets);
      expect(find.text('Spend'), findsWidgets);
      expect(find.text('Purchases'), findsWidgets);
      expect(find.text('Cost per purchase'), findsWidgets);
      // No way to act: no queue link, no state button, no pencil.
      expect(find.byKey(const ValueKey('paid-open-queue')), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey &&
              (w.key! as ValueKey).value.toString().startsWith('set-state-'),
        ),
        findsNothing,
      );
      expect(find.byTooltip('Edit'), findsNothing);
    });

    testWidgets('the queue screen has no add, no handles, no remove', (
      tester,
    ) async {
      usePhone(tester, height: 1600);
      final c = await pumpStudio(tester, role: 'founder');
      await goTo(tester, c, '/more/paid/queue');
      expect(find.byKey(const ValueKey('queue-add')), findsNothing);
      expect(find.byIcon(Icons.drag_handle), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
    });

    testWidgets('Today has one folded "Paid" line that opens on a tap', (
      tester,
    ) async {
      usePhone(tester, height: 1700);
      await pumpStudio(tester, role: 'founder');
      final card = find.byKey(const ValueKey('paid-week-card'));
      expect(card, findsOneWidget);
      // The fixtures are from November: no round in the last 7 days, so the
      // card names the latest round.
      expect(find.textContaining('Paid, last round'), findsOneWidget);
      expect(find.textContaining('ads ran'), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-week-open')), findsNothing);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('paid-week-open')), findsOneWidget);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('paid-week-open')), findsNothing);
    });

    testWidgets('Today shows no paid action block to the founder', (
      tester,
    ) async {
      usePhone(tester, height: 2600);
      await pumpStudio(tester, role: 'founder');
      expect(find.byKey(const ValueKey('today-block-adsDue')), findsNothing);
    });
  });

  group('the lead runs paid', () {
    testWidgets('More > Paid is the full overview with the queue link', (
      tester,
    ) async {
      usePhone(tester, height: 2600);
      final c = await pumpStudio(tester, role: 'lead');
      await goTo(tester, c, '/more/paid');
      expect(find.byKey(const ValueKey('paid-overview')), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-results')), findsNothing);
      expect(find.byKey(const ValueKey('paid-open-queue')), findsOneWidget);
    });

    testWidgets('the paid reads are on his Today, and the card is not', (
      tester,
    ) async {
      usePhone(tester, height: 2600);
      await pumpStudio(tester, role: 'lead');
      expect(find.byKey(const ValueKey('today-block-adsDue')), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-week-card')), findsNothing);
    });
  });

  group('outcomes and totals', () {
    final round = PaidRound.fromJson(
      jsonDecode(studioFixtures['paid.round_get']!) as Map<String, dynamic>,
    );
    PaidAd ad(String id) => round.ads.firstWhere((a) => a.id == id);

    test('winner and in scale win, off is retired, the rest is running', () {
      expect(outcomeOf(ad('AD-00013')), PaidOutcome.running); // Testing
      expect(outcomeOf(ad('AD-00011')), PaidOutcome.winner); // In scale
      expect(
        outcomeOf(ad('AD-00013').copyWith(state: AdState.off)),
        PaidOutcome.retired,
      );
      expect(
        outcomeOf(ad('AD-00013').copyWith(state: AdState.winner)),
        PaidOutcome.winner,
      );
      expect(
        outcomeOf(ad('AD-00013').copyWith(state: null)),
        PaidOutcome.running,
      );
    });

    test(
      'totals add the ads that have numbers; cost per purchase is spend / purchases',
      () {
        final t = PaidTotals.of([round]);
        expect((t.ads, t.spend, t.purchases, t.cpa), (2, 5111, 27, 189));
        expect(const PaidTotals(ads: 0, spend: 0, purchases: 0).cpa, isNull);
      },
    );
  });
}
