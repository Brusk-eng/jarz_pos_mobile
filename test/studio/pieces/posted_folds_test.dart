import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

/// Posted things are folded by default on every page (founder focus, 10 Dec
/// 2026): a "Posted · N" header, closed until tapped; unposted items stay as
/// they were.
Map<String, String> _withPostedPiece() => patchedFixtures({
  'pieces.list': (j) {
    final first = Map<String, dynamic>.from((j['items'] as List).first as Map);
    (j['items'] as List).add({
      ...first,
      'id': 'PC-09999',
      'title': 'Already out',
      'stage': 'Posted',
    });
  },
});

void main() {
  group('List view', () {
    testWidgets('posted pieces sit under a folded "Posted · 1"', (
      tester,
    ) async {
      await pumpFeature(tester, fixtures: _withPostedPiece(), height: 1600);
      await tester.tap(find.byKey(const ValueKey('view-list')));
      await tester.pumpAndSettle();
      expect(find.text('Posted · 1'), findsOneWidget);
      expect(find.text('Already out'), findsNothing);
      // The unposted pieces are exactly as they were.
      expect(find.byKey(const ValueKey('piece-card-PC-00163')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('posted-group-pieces.list')));
      await tester.pumpAndSettle();
      expect(find.text('Already out'), findsOneWidget);
    });

    testWidgets('the fold is Arabic too', (tester) async {
      await pumpFeature(
        tester,
        fixtures: _withPostedPiece(),
        locale: 'ar',
        height: 1600,
      );
      await tester.tap(find.byKey(const ValueKey('view-list')));
      await tester.pumpAndSettle();
      expect(find.text('اتنشر · 1'), findsOneWidget);
    });

    testWidgets('a person who opened it finds it open next time', (
      tester,
    ) async {
      await pumpFeature(
        tester,
        fixtures: _withPostedPiece(),
        prefs: {
          'studio.expandedGroups.abdelrahman@example.test': ['pieces.list'],
        },
        height: 1600,
      );
      await tester.tap(find.byKey(const ValueKey('view-list')));
      await tester.pumpAndSettle();
      expect(find.text('Already out'), findsOneWidget);
    });
  });

  group('Board', () {
    testWidgets('on a phone Posted and Read are one tap-to-open line', (
      tester,
    ) async {
      await pumpFeature(tester, height: 1000);
      await tapKey(tester, 'board-tab-Posted');
      expect(find.byKey(const ValueKey('board-fold-Posted')), findsOneWidget);
      expect(find.byKey(const ValueKey('piece-card-PC-00182')), findsNothing);
      await tapKey(tester, 'board-fold-Posted');
      expect(find.byKey(const ValueKey('board-fold-Posted')), findsNothing);
      expect(find.byKey(const ValueKey('board-unfold-Posted')), findsOneWidget);
      // Idea is not a posted column: it never folds.
      await tapKey(tester, 'board-tab-Idea');
      expect(find.byKey(const ValueKey('board-fold-Idea')), findsNothing);
    });

    testWidgets('on a wide screen they are narrow headers with the count', (
      tester,
    ) async {
      await pumpFeature(tester, width: 3000, height: 800);
      for (final stage in ['Posted', 'Read']) {
        final fold = find.byKey(ValueKey('board-fold-$stage'));
        expect(fold, findsOneWidget);
        expect(tester.getSize(fold).width, lessThanOrEqualTo(64));
      }
      expect(find.byKey(const ValueKey('board-fold-Idea')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('board-fold-Posted')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('board-fold-Posted')), findsNothing);
      expect(find.byKey(const ValueKey('board-unfold-Posted')), findsOneWidget);
    });
  });

  group('This week', () {
    testWidgets('published posts and posted pieces fold, the rest stays', (
      tester,
    ) async {
      await pumpFeature(
        tester,
        height: 1600,
        fixtures: patchedFixtures({
          'pieces.this_week': (j) {
            final g = (j['groups'] as List).first as Map;
            (g['pieces'] as List).add({
              ...(g['pieces'] as List).first as Map,
              'id': 'PC-08888',
              'title': 'Out last week',
              'stage': 'Posted',
            });
          },
        }),
      );
      await tester.tap(find.byKey(const ValueKey('view-week')));
      await tester.pumpAndSettle();
      expect(find.text('Out last week'), findsNothing);
      expect(find.byKey(const ValueKey('posted-group-week')), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('posted-group-week')).first);
      await tester.pumpAndSettle();
      expect(find.text('Out last week'), findsOneWidget);
    });
  });
}
