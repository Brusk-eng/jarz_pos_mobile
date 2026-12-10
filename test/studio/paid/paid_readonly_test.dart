import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';
import 'package:jarz_pos/src/studio/data/models/studio_enums.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/features/assets/presentation/asset_screen.dart';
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
      usePhone(tester, height: 3200);
      final c = await pumpStudio(tester, role: 'founder');
      await goTo(tester, c, '/more/paid');
      expect(find.byKey(const ValueKey('paid-results')), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-overview')), findsNothing);
      // Totals, the period switch, then each campaign with its ads.
      expect(find.byKey(const ValueKey('paid-totals')), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-period')), findsOneWidget);
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('Since 1 Nov'), findsOneWidget);
      expect(find.textContaining('WIN – scale'), findsOneWidget);
      expect(find.textContaining('Winners'), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-ad-W1')), findsOneWidget);
      // The creative's title, how it ended and the numbers.
      expect(find.text('Static 1'), findsWidgets);
      expect(find.text('Scaled'), findsWidgets);
      expect(find.text('Running'), findsWidgets);
      expect(find.text('Stopped'), findsWidgets);
      expect(find.text('No purchases yet'), findsWidgets);
      expect(find.text('Spend'), findsWidgets);
      expect(find.text('Purchases'), findsWidgets);
      expect(find.text('Cost per purchase'), findsWidgets);
      expect(find.byKey(const ValueKey('paid-line-T2')), findsOneWidget);
      expect(find.textContaining('Within the line'), findsWidgets);
      expect(find.byKey(const ValueKey('paid-lifetime-L1')), findsOneWidget);
      // No way to act: no queue link, no state button, no pencil.
      expect(find.byKey(const ValueKey('paid-open-queue')), findsNothing);
      expect(find.byKey(const ValueKey('paid-open-results')), findsNothing);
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

    testWidgets('the period switch changes what the screen asks for', (
      tester,
    ) async {
      usePhone(tester, height: 3200);
      final c = await pumpStudio(tester, role: 'founder');
      await goTo(tester, c, '/more/paid');
      expect(c.read(paidPeriodProvider), PaidPeriod.sinceNov);
      await tester.tap(find.text('Last 7 days'));
      await tester.pumpAndSettle();
      expect(c.read(paidPeriodProvider), PaidPeriod.week);
      expect(find.byKey(const ValueKey('paid-results')), findsOneWidget);
    });

    testWidgets('an ad with a piece opens the piece', (tester) async {
      usePhone(tester, height: 3200);
      final c = await pumpStudio(tester, role: 'founder');
      await goTo(tester, c, '/more/paid');
      await tester.ensureVisible(find.byKey(const ValueKey('paid-ad-W1')));
      await tester.tap(find.byKey(const ValueKey('paid-ad-W1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('paid-results')), findsNothing);
    });

    testWidgets(
      'an ad with no piece but a Library file shows the file and opens it',
      (tester) async {
        usePhone(tester, height: 3200);
        final c = await pumpStudio(tester, role: 'founder');
        await goTo(tester, c, '/more/paid');
        final card = find.byKey(const ValueKey('paid-ad-L1'));
        await tester.ensureVisible(card);
        // The file's title leads; the ad code stays as the small second line.
        expect(
          find.text('T08A · v4 · Message: taste and layers'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('paid-ad-code-L1')), findsOneWidget);
        expect(find.text('lifetime-only'), findsOneWidget);
        await tester.tap(card);
        await tester.pumpAndSettle();
        final screen = tester.widget<AssetScreen>(find.byType(AssetScreen));
        expect(screen.assetId, 'AST-0002103');
      },
    );

    testWidgets(
      'an ad with a piece keeps its code as a second line, one with neither has none',
      (tester) async {
        usePhone(tester, height: 3200);
        final c = await pumpStudio(tester, role: 'founder');
        await goTo(tester, c, '/more/paid');
        expect(find.byKey(const ValueKey('paid-ad-code-W1')), findsOneWidget);
        expect(find.byKey(const ValueKey('paid-ad-code-O1')), findsNothing);
      },
    );

    testWidgets('in Arabic the screen speaks Arabic', (tester) async {
      usePhone(tester, height: 3200);
      final c = await pumpStudio(tester, role: 'founder', locale: 'ar');
      await goTo(tester, c, '/more/paid');
      expect(find.text('آخر 7 أيام'), findsOneWidget);
      expect(find.text('من 1 نوفمبر'), findsOneWidget);
      expect(find.text('اتوسّع'), findsWidgets);
      expect(find.text('تكلفة الشراء'), findsWidgets);
    });

    for (final locale in ['en', 'ar']) {
      testWidgets('the results view at 360 px has no overflow ($locale)', (
        tester,
      ) async {
        usePhone(tester, width: 360, height: 3600);
        final c = await pumpStudio(tester, role: 'founder', locale: locale);
        await goTo(tester, c, '/more/paid');
        expect(find.byKey(const ValueKey('paid-results')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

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
      expect(find.textContaining('Paid this week: 7 ads ran'), findsOneWidget);
      expect(find.textContaining('5,400'), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-week-open')), findsNothing);
      await tester.tap(card);
      await tester.pumpAndSettle();
      // Opened: the 5 ads that spent most this week, and the link.
      expect(find.byKey(const ValueKey('paid-week-open')), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-week-ad-W1')), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey &&
              (w.key! as ValueKey).value.toString().startsWith('paid-week-ad-'),
        ),
        findsNWidgets(5),
      );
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

    testWidgets('the overview has a Results entry to the same view', (
      tester,
    ) async {
      usePhone(tester, height: 2600);
      final c = await pumpStudio(tester, role: 'lead');
      await goTo(tester, c, '/more/paid');
      await tester.tap(find.byKey(const ValueKey('paid-open-results')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('paid-results')), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-open-queue')), findsNothing);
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

  group('results helpers', () {
    final results = PaidResults.fromJson(
      jsonDecode(studioFixtures['paid.results']!) as Map<String, dynamic>,
    );

    test('winners come first, the rest keep the server order', () {
      final names = orderedCampaigns(results.campaigns).map((c) => c.name);
      expect(names.first, startsWith('WIN'));
      expect(
        names.skip(1),
        results.campaigns
            .where((c) => c.kind != CampaignKind.winners)
            .map((c) => c.name),
      );
    });

    test('the top ads are the five that spent most, across campaigns', () {
      final top = topAdsBySpend(results);
      expect(top.length, 5);
      final spends = top.map((a) => a.figures.spend).toList();
      expect(spends, [...spends]..sort((a, b) => b.compareTo(a)));
      expect(top.first.id, 'W1');
      expect(adCount(results), 7);
    });

    test('the 7-day period starts 6 days before today, Cairo time', () {
      final now = DateTime.utc(2026, 12, 10, 12);
      expect(paidSinceFor(PaidPeriod.week, now: now), '2026-12-04');
      expect(paidSinceFor(PaidPeriod.sinceNov), '2026-11-01');
    });
  });
}
