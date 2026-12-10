import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'harness.dart';

const _paidPrefs = {'studio.mode.device': 'paid'};

/// The y position of a keyed widget (top edge), to check the order.
double _top(WidgetTester tester, String key) =>
    tester.getTopLeft(find.byKey(ValueKey(key))).dy;

void main() {
  group('Paid mode: the four groups of pieces.paid_view', () {
    testWidgets('in this order, each with its count', (tester) async {
      await pumpFeature(tester, prefs: _paidPrefs, height: 3000);
      expect(find.text('Ready for ads · 1'), findsOneWidget);
      expect(find.text('In ads now · 1'), findsOneWidget);
      expect(find.text('Ran before · 1'), findsOneWidget);
      expect(find.text('Needs a fix for ads · 1'), findsOneWidget);
      final tops = [
        _top(tester, 'paid-group-ready'),
        _top(tester, 'paid-group-in-ads'),
        _top(tester, 'paid-group-ran-before'),
        _top(tester, 'paid-group-needs-fix'),
      ];
      expect(tops, [...tops]..sort());
    });

    testWidgets('each item is the piece card; in ads shows 7-day figures', (
      tester,
    ) async {
      final h = await pumpFeature(tester, prefs: _paidPrefs, height: 3000);
      // Ready for ads: just the card.
      expect(find.byKey(const ValueKey('piece-card-PC-00331')), findsOneWidget);
      expect(find.text('A jar for the late shift'), findsOneWidget);
      // In ads now: 700 EGP, 7 purchases, 100 EGP each over the last 7 days.
      expect(
        find.text('Last 7 days: EGP 700 · 7 purchases · EGP 100 each'),
        findsOneWidget,
      );
      // Ran before: totals since 1 Nov and the outcome chip.
      expect(
        find.text('Since 1 Nov: EGP 1,900 · 12 purchases · EGP 158 each'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('paid-view-outcome-PC-00112')),
        findsOneWidget,
      );
      expect(find.text('Stopped'), findsOneWidget);
      // Needs a fix carries its verdict.
      expect(find.text('FIX'), findsOneWidget);
      // Tap opens the piece, as everywhere.
      await tester.tap(find.byKey(const ValueKey('piece-card-PC-00163')));
      await tester.pumpAndSettle();
      expect(locationOf(h), '/pieces/PC-00163');
    });

    testWidgets('a scaled ad says scaled', (tester) async {
      await pumpFeature(
        tester,
        prefs: _paidPrefs,
        height: 3000,
        fixtures: patchedFixtures({
          'pieces.paid_view': (j) {
            final items = (j['ran_before'] as Map)['items'] as List;
            (items.first as Map)['outcome'] = 'scaled';
          },
        }),
      );
      expect(find.text('Scaled'), findsOneWidget);
    });

    testWidgets('a group with no items says so, its count still shows', (
      tester,
    ) async {
      await pumpFeature(
        tester,
        prefs: _paidPrefs,
        height: 3000,
        fixtures: patchedFixtures({
          'pieces.paid_view': (j) {
            j['needs_fix'] = {'count': 0, 'items': []};
          },
        }),
      );
      expect(find.text('Needs a fix for ads · 0'), findsOneWidget);
      expect(find.text('Nothing here right now.'), findsOneWidget);
    });

    testWidgets('Arabic', (tester) async {
      await pumpFeature(tester, prefs: _paidPrefs, height: 3000, locale: 'ar');
      expect(find.text('جاهزة للإعلانات · 1'), findsOneWidget);
      expect(find.text('في الإعلانات دلوقتي · 1'), findsOneWidget);
      expect(find.text('اشتغلت قبل كده · 1'), findsOneWidget);
      expect(find.text('محتاجة تصليح للإعلانات · 1'), findsOneWidget);
    });

    testWidgets('a link to the results (More > Paid)', (tester) async {
      final h = await pumpFeature(
        tester,
        prefs: _paidPrefs,
        height: 3000,
        extraRoutes: [
          GoRoute(
            path: '/more/paid',
            builder: (_, _) => const Scaffold(body: Text('PAID RESULTS')),
          ),
        ],
      );
      await tapKey(tester, 'paid-view-open-results');
      expect(locationOf(h), '/more/paid');
    });
  });
}
