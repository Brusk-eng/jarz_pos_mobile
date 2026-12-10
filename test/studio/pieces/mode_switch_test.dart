import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/features/assets/assets_routes.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'harness.dart';

/// The `mode` each call to [key] was made with, in order (null = not sent).
List<String?> modeOf(StudioTestHarness h, String key) => [
  for (final c in h.api.callLog)
    if (c.key == key) c.params['mode'] as String?,
];

void main() {
  group('Organic / Paid switch (contract 1.13)', () {
    testWidgets('founder: organic by default, mode=organic is sent', (
      tester,
    ) async {
      final h = await pumpFeature(tester);
      expect(find.byKey(const ValueKey('studio-mode-switch')), findsOneWidget);
      expect(find.byKey(const ValueKey('paid-view')), findsNothing);
      expect(modeOf(h, 'pieces.board'), ['organic']);
      // The three other views send it too.
      await tapKey(tester, 'view-week');
      await tapKey(tester, 'view-list');
      await tapKey(tester, 'view-ready');
      for (final key in ['pieces.this_week', 'pieces.list', 'pieces.ready']) {
        final modes = modeOf(h, key);
        expect(modes, isNotEmpty, reason: key);
        expect(modes.every((m) => m == 'organic'), isTrue, reason: key);
      }
      expect(modeOf(h, 'pieces.paid_view'), isEmpty);
    });

    testWidgets('Paid replaces the body, is remembered on this device', (
      tester,
    ) async {
      final h = await pumpFeature(tester, height: 1600);
      await tapKey(tester, 'mode-paid');
      expect(find.byKey(const ValueKey('paid-view')), findsOneWidget);
      expect(find.byKey(const ValueKey('pieces-view-switch')), findsNothing);
      expect(modeOf(h, 'pieces.paid_view'), [null]);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('studio.mode.device'), 'paid');
      // And back to organic.
      await tapKey(tester, 'mode-organic');
      expect(find.byKey(const ValueKey('paid-view')), findsNothing);
      expect(find.byKey(const ValueKey('pieces-view-switch')), findsOneWidget);
      expect(prefs.getString('studio.mode.device'), 'organic');
    });

    testWidgets('the saved choice is read next time, whoever signs in', (
      tester,
    ) async {
      // The key carries no person: it is per device.
      await pumpFeature(
        tester,
        role: 'lead',
        prefs: {'studio.mode.device': 'paid'},
        height: 1600,
      );
      expect(find.byKey(const ValueKey('paid-view')), findsOneWidget);
    });

    testWidgets('the lead has the switch', (tester) async {
      await pumpFeature(tester, role: 'lead');
      expect(find.byKey(const ValueKey('studio-mode-switch')), findsOneWidget);
    });

    for (final role in ['creator', 'story']) {
      testWidgets('$role: no switch, nothing sent, Paid never shows', (
        tester,
      ) async {
        // Even with Paid saved on the device.
        final h = await pumpFeature(
          tester,
          role: role,
          prefs: {'studio.mode.device': 'paid'},
        );
        expect(find.byKey(const ValueKey('studio-mode-switch')), findsNothing);
        expect(find.byKey(const ValueKey('paid-view')), findsNothing);
        expect(
          find.byKey(const ValueKey('pieces-view-switch')),
          findsOneWidget,
        );
        expect(modeOf(h, 'pieces.board'), [null]);
        expect(modeOf(h, 'pieces.paid_view'), isEmpty);
      });
    }

    testWidgets('Arabic labels stay readable', (tester) async {
      await pumpFeature(tester, locale: 'ar');
      expect(find.byKey(const ValueKey('studio-mode-switch')), findsOneWidget);
    });
  });

  group('The Library follows the switch', () {
    testWidgets('Paid asks assets.list for mode=paid; Organic sends nothing', (
      tester,
    ) async {
      final h = await pumpFeature(
        tester,
        location: '/assets',
        extraRoutes: assetsRoutes(),
        height: 1200,
      );
      expect(modeOf(h, 'assets.list'), [null]);
      await tapKey(tester, 'mode-paid');
      expect(modeOf(h, 'assets.list').last, 'paid');
    });

    testWidgets('/library?not_in_piece=1 asks for them and says why', (
      tester,
    ) async {
      final h = await pumpFeature(
        tester,
        location: '/library?not_in_piece=1',
        extraRoutes: assetsRoutes(),
        height: 1200,
      );
      expect(find.byKey(const ValueKey('not-in-piece-banner')), findsOneWidget);
      final calls = [
        for (final c in h.api.callLog)
          if (c.key == 'assets.list') c.params['not_in_piece'],
      ];
      expect(calls.last, true);
      // "Show all" drops the filter and the banner.
      await tapKey(tester, 'not-in-piece-show-all');
      expect(find.byKey(const ValueKey('not-in-piece-banner')), findsNothing);
      final after = [
        for (final c in h.api.callLog)
          if (c.key == 'assets.list') c.params['not_in_piece'],
      ];
      expect(after.last, isNull);
    });
  });
}
