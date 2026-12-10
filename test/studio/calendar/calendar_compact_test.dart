import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/src/studio/core/l10n/studio_locale.dart';

import '../pieces/harness.dart';

Future<void> _openFilters(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('calendar-filter')));
  await tester.pumpAndSettle();
}

void main() {
  group('Calendar: compact header', () {
    testWidgets('no pills and no badge while no filter is on', (tester) async {
      await pumpFeature(tester, location: '/calendar', height: 3000);
      expect(find.byKey(const ValueKey('filter-pills')), findsNothing);
      expect(
        tester
            .widget<Badge>(find.byKey(const ValueKey('calendar-filter-badge')))
            .isLabelVisible,
        isFalse,
      );
    });

    testWidgets('a filter shows a pill and a badge, and the pill clears it', (
      tester,
    ) async {
      await pumpFeature(tester, location: '/calendar', height: 3000);
      await _openFilters(tester);
      await tester.tap(find.byKey(const ValueKey('status-scheduled')));
      await tester.tap(find.byKey(const ValueKey('channel-Feed reel')));
      await tester.pumpAndSettle();
      // Close the sheet.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pill-status')), findsOneWidget);
      expect(find.byKey(const ValueKey('pill-channel')), findsOneWidget);
      final badge = tester.widget<Badge>(
        find.byKey(const ValueKey('calendar-filter-badge')),
      );
      expect(badge.isLabelVisible, isTrue);
      expect((badge.label! as Text).data, '2');

      final del = find.descendant(
        of: find.byKey(const ValueKey('pill-status')),
        matching: find.byTooltip('Clear filters'),
      );
      await tester.ensureVisible(del);
      await tester.pumpAndSettle();
      await tester.tap(del);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pill-status')), findsNothing);
      expect(find.byKey(const ValueKey('pill-channel')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('pill-channel')),
          matching: find.byTooltip('Clear filters'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('filter-pills')), findsNothing);
    });

    testWidgets('Clear filters in the sheet clears both', (tester) async {
      await pumpFeature(tester, location: '/calendar', height: 3000);
      await _openFilters(tester);
      await tester.tap(find.byKey(const ValueKey('status-scheduled')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pill-status')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('filters-clear')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pill-status')), findsNothing);
    });

    testWidgets('the ⋮ menu holds what changed, won\'t post and language', (
      tester,
    ) async {
      final h = await pumpFeature(tester, location: '/calendar', height: 3000);
      expect(find.byKey(const ValueKey('lang-switch')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('calendar-menu')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('calendar-changes')), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-skipped')), findsOneWidget);
      expect(find.byKey(const ValueKey('calendar-language')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('calendar-language')));
      await tester.pumpAndSettle();
      expect(h.container.read(studioLocaleProvider).languageCode, 'ar');
    });

    testWidgets('the toolbar does not overflow at 360 dp in Arabic', (
      tester,
    ) async {
      await pumpFeature(
        tester,
        location: '/calendar',
        height: 3000,
        locale: 'ar',
        width: 360,
      );
      expect(tester.takeException(), isNull);
      for (final k in [
        'calendar-prev',
        'calendar-label',
        'calendar-next',
        'calendar-today',
        'calendar-mode',
        'calendar-filter',
      ]) {
        final box = tester.getRect(find.byKey(ValueKey(k)));
        expect(box.left, greaterThanOrEqualTo(0), reason: k);
        expect(box.right, lessThanOrEqualTo(360), reason: k);
      }
      // One row: every control shares the label's vertical band.
      final label = tester.getRect(
        find.byKey(const ValueKey('calendar-label')),
      );
      final filter = tester.getRect(
        find.byKey(const ValueKey('calendar-filter')),
      );
      expect((label.center.dy - filter.center.dy).abs(), lessThan(8));
    });

    testWidgets('and in English at 360 dp', (tester) async {
      await pumpFeature(tester, location: '/calendar', height: 3000);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the banner is one line, about 40 dp', (tester) async {
      await pumpFeature(tester, location: '/calendar', height: 3000);
      final box = tester.getSize(find.byKey(const ValueKey('calendar-banner')));
      expect(box.height, lessThan(48));
    });

    testWidgets('a dense week card is under 90 dp', (tester) async {
      await pumpFeature(tester, location: '/calendar', height: 4000);
      // The week's one published post is folded into a chip; open it.
      await tester.tap(
        find.byKey(const ValueKey('posted-group-calendar')).first,
      );
      await tester.pumpAndSettle();
      final tile = find.byKey(const ValueKey('post-tile-SP-2026-00190'));
      expect(tester.getSize(tile).height, lessThan(90));
    });

    for (final loc in ['en', 'ar']) {
      testWidgets('two pills fit side by side at 360 dp ($loc)', (
        tester,
      ) async {
        await pumpFeature(
          tester,
          location: '/calendar',
          height: 3000,
          locale: loc,
        );
        await _openFilters(tester);
        await tester.tap(find.byKey(const ValueKey('status-scheduled')));
        await tester.tap(find.byKey(const ValueKey('channel-Feed reel')));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(10, 10));
        await tester.pumpAndSettle();
        final a = tester.getRect(find.byKey(const ValueKey('pill-channel')));
        final b = tester.getRect(find.byKey(const ValueKey('pill-status')));
        // Both pills fit in the 360 dp row, one after the other.
        expect(a.width + b.width, lessThan(360 - 32));
        for (final r in [a, b]) {
          expect(r.left, greaterThanOrEqualTo(0));
          expect(r.right, lessThanOrEqualTo(360));
        }
      });
    }
  });
}
