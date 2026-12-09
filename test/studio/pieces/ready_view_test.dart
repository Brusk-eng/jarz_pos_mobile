import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/roles/studio_role.dart';
import 'package:jarz_pos/src/studio/features/pieces/presentation/ready_card.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:jarz_pos/src/studio/shared/hide_stories.dart';

import 'harness.dart';

/// The `exclude_format` each call to [key] was made with, in order.
List<String?> excludeOf(StudioTestHarness h, String key) => [
  for (final c in h.api.callLog)
    if (c.key == key) c.params['exclude_format'] as String?,
];

void main() {
  group('Hide stories: who starts with it on', () {
    test('founder and lead on; everyone else off', () {
      expect(hideStoriesDefault(StudioRole.founder), isTrue);
      expect(hideStoriesDefault(StudioRole.lead), isTrue);
      expect(hideStoriesDefault(StudioRole.story), isFalse);
      expect(hideStoriesDefault(StudioRole.creator), isFalse);
      expect(hideStoriesDefault(null), isFalse);
    });
  });

  group('Ready view', () {
    testWidgets('its own tab and route, three sections with counts', (
      tester,
    ) async {
      final h = await pumpFeature(tester);
      await tapKey(tester, 'view-ready');
      expect(locationOf(h), '/pieces/ready');
      expect(find.byKey(const ValueKey('ready-list')), findsOneWidget);
      expect(find.text('Ready to use · 1'), findsOneWidget);
      expect(find.text('Waiting for your tap · 0'), findsOneWidget);
      expect(find.text('Next 14 days · 1'), findsOneWidget);
      // Grouped by format, the count in the group header.
      expect(find.text('Reel · 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('ready-use-reel')), findsOneWidget);
      // A card with a thumbnail opens the piece.
      expect(find.byKey(const ValueKey('piece-card-PC-00112')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('piece-card-PC-00112')));
      await tester.pumpAndSettle();
      expect(locationOf(h), '/pieces/PC-00112');
    });

    testWidgets('opening /pieces/ready straight away lands on it', (
      tester,
    ) async {
      await pumpFeature(tester, location: '/pieces/ready');
      expect(find.byKey(const ValueKey('ready-list')), findsOneWidget);
    });

    testWidgets('the other tabs still work from there', (tester) async {
      final h = await pumpFeature(tester, location: '/pieces/ready');
      await tapKey(tester, 'view-list');
      expect(locationOf(h), '/pieces');
      expect(find.byKey(const ValueKey('ready-list')), findsNothing);
    });

    testWidgets('it asks the server to leave stories out while hidden', (
      tester,
    ) async {
      final h = await pumpFeature(tester, location: '/pieces/ready');
      expect(excludeOf(h, 'pieces.ready'), ['story']);
    });

    testWidgets('empty sections say so', (tester) async {
      await pumpFeature(
        tester,
        location: '/pieces/ready',
        fixtures: patchedFixtures({
          'pieces.ready': (j) {
            for (final k in ['ready', 'waiting', 'next14']) {
              j[k]['count'] = 0;
              j[k]['items'] = [];
            }
          },
        }),
      );
      expect(find.text('Ready to use · 0'), findsOneWidget);
      expect(find.text('Nothing here right now.'), findsNWidgets(3));
    });

    testWidgets('the count card on Today reads the numbers', (tester) async {
      final h = await pumpFeature(
        tester,
        location: '/card',
        extraRoutes: [
          GoRoute(
            path: '/card',
            builder: (_, _) => const Scaffold(body: ReadyCountCard()),
          ),
        ],
      );
      expect(find.text('Ready to use: 1 · Waiting for you: 0'), findsOneWidget);
      expect(
        h.api.callLog.where((c) => c.key == 'pieces.ready').last.params,
        containsPair('counts_only', true),
      );
      await tester.tap(find.byKey(const ValueKey('ready-count-card')));
      await tester.pumpAndSettle();
      expect(locationOf(h), '/pieces/ready');
    });
  });

  group('Hide stories switch', () {
    testWidgets('on for the founder: chip says so, every list is asked', (
      tester,
    ) async {
      final h = await pumpFeature(tester);
      expect(find.text('Stories hidden · Show'), findsOneWidget);
      expect(excludeOf(h, 'pieces.board'), ['story']);
    });

    testWidgets('tapping Show reads the board again with stories in', (
      tester,
    ) async {
      final h = await pumpFeature(tester);
      await tester.tap(find.byKey(const ValueKey('hide-stories-chip')));
      await tester.pumpAndSettle();
      expect(find.text('Hide stories'), findsOneWidget);
      expect(excludeOf(h, 'pieces.board'), ['story', null]);
      // Kept across a reload: it is in the device storage under this person.
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where(
        (k) => k.startsWith('studio.hideStories.'),
      );
      expect(keys, hasLength(1));
      expect(prefs.getBool(keys.single), isFalse);
    });

    testWidgets('off for the story lead', (tester) async {
      final h = await pumpFeature(tester, role: 'story');
      expect(find.text('Hide stories'), findsOneWidget);
      expect(excludeOf(h, 'pieces.board'), [null]);
    });

    testWidgets('a saved choice wins over the role default', (tester) async {
      final h = await pumpFeature(
        tester,
        role: 'story',
        prefs: {'studio.hideStories.reem@example.test': true},
      );
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pumpAndSettle();
      expect(h.container.read(hideStoriesProvider), isTrue);
      expect(find.text('Stories hidden · Show'), findsOneWidget);
    });

    testWidgets('the List and This week views are asked too', (tester) async {
      final h = await pumpFeature(tester);
      await tapKey(tester, 'view-list');
      await tapKey(tester, 'view-week');
      expect(excludeOf(h, 'pieces.list').last, 'story');
      expect(excludeOf(h, 'pieces.this_week'), ['story']);
    });

    testWidgets('the Calendar is asked and shows the chip', (tester) async {
      final h = await pumpFeature(tester, location: '/calendar');
      expect(find.byKey(const ValueKey('hide-stories-chip')), findsOneWidget);
      expect(excludeOf(h, 'calendar.range'), everyElement('story'));
      expect(excludeOf(h, 'calendar.range'), isNotEmpty);
    });
  });
}
