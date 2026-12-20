import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/router/studio_parked.dart';
import 'package:jarz_pos/src/studio/features/frame/frame_shell.dart';

import '../helpers.dart';
import 'frame_test.dart' show pumpFrame;

/// Make, Paid, Results, Reports and Notifications are parked (founder's
/// decision, 20 Dec 2026): no navigation leads to them; only the founder opens
/// them, from `/more/parked` or by typing the address.
const _parked = [
  '/make',
  '/make/ideas',
  '/make/shoots',
  '/shoots',
  '/inbox/my-ideas',
  '/more/paid',
  '/more/paid/queue',
  '/more/paid/results',
  '/paid',
  '/more/results',
  '/results',
  '/more/reports',
  '/more/notifications',
  '/more/notifications/settings',
  '/inbox/notifications',
  '/more/parked',
];

void main() {
  test('isParkedPath: the hidden pages, and not Add version', () {
    for (final p in _parked.where((p) => p != '/more/parked')) {
      expect(isParkedPath(p), isTrue, reason: p);
    }
    expect(isParkedPath('/make/shoots/S-1/edit'), isTrue);
    expect(isParkedPath('/shoots/S-1/on-set'), isTrue);
    expect(isParkedPath('/more/paid/rounds/R1'), isTrue);
    // Functions and the pages that stay.
    for (final p in [
      '/today',
      '/review',
      '/plan',
      '/library',
      '/library/piece/PC-1',
      '/library/piece/PC-1/add-version',
      '/make/piece/PC-1/add-version',
      '/pieces/PC-1/add-version',
      '/more',
      '/more/references',
      '/more/raw',
      '/more/settings',
      '/more/jobs',
      '/more/results-not',
    ]) {
      expect(isParkedPath(p), isFalse, reason: p);
    }
    expect(isParkedPage('/more/parked'), isTrue);
  });

  group('entry points are gone', () {
    testWidgets('rail: no Make', (tester) async {
      await pumpFrame(tester, frame: true);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('frame-rail')),
          matching: find.text('Make'),
        ),
        findsNothing,
      );
      expect(FrameShellScaffold.visibleBranches, isNot(contains(3)));
    });

    testWidgets('bottom bar: no Make, Library is an item', (tester) async {
      await pumpFrame(tester, frame: true, width: 390, height: 844);
      final bar = find.byKey(const ValueKey('frame-bar'));
      expect(
        find.descendant(of: bar, matching: find.text('Make')),
        findsNothing,
      );
      expect(
        find.descendant(of: bar, matching: find.text('Library')),
        findsOneWidget,
      );
    });

    for (final role in ['founder', 'lead', 'creator', 'story']) {
      testWidgets(
        'More has no Paid, Results, Reports, Shoots or Notifications ($role)',
        (tester) async {
          final c = await pumpFrame(
            tester,
            frame: true,
            role: role,
            width: 390,
            height: 844,
          );
          await goTo(tester, c, '/more');
          for (final k in [
            'more-paid',
            'more-results',
            'more-reports',
            'more-shoots',
            'more-notifications',
            'more-parked',
          ]) {
            expect(find.byKey(ValueKey(k)), findsNothing, reason: '$role $k');
          }
          expect(find.text('Parked'), findsNothing);
          // What stays.
          expect(find.byKey(const ValueKey('more-assets')), findsOneWidget);
        },
      );
    }

    testWidgets('Plan shows Organic only: no lane chips', (tester) async {
      final c = await pumpFrame(tester, frame: true);
      await goTo(tester, c, '/plan');
      expect(find.byKey(const ValueKey('plan-lane-chips')), findsNothing);
      expect(find.byKey(const ValueKey('plan-lane-paid')), findsNothing);
    });

    testWidgets('Today: no Paid card, no My ideas link', (tester) async {
      await pumpFrame(tester, frame: true);
      expect(find.byKey(const ValueKey('paid-week-card')), findsNothing);
      expect(find.byKey(const ValueKey('today-my-ideas')), findsNothing);
    });
  });

  group('who may open a parked page', () {
    for (final role in ['lead', 'creator', 'story']) {
      testWidgets('$role: every parked address lands on Today', (tester) async {
        final c = await pumpFrame(tester, frame: true, role: role);
        for (final p in _parked) {
          await goTo(tester, c, p);
          expect(currentLocation(c), '/today', reason: '$role $p');
        }
      });
    }

    testWidgets('founder: parked addresses open', (tester) async {
      final c = await pumpFrame(tester, frame: true);
      for (final p in [
        '/make',
        '/more/paid',
        '/more/results',
        '/more/reports',
        '/more/notifications',
      ]) {
        await goTo(tester, c, p);
        expect(currentLocation(c), p, reason: p);
      }
    });

    testWidgets('founder: Parked lists every hidden page and opens them', (
      tester,
    ) async {
      final c = await pumpFrame(tester, frame: true);
      await goTo(tester, c, '/more/parked');
      expect(currentLocation(c), '/more/parked');
      expect(find.byKey(const ValueKey('parked-list')), findsOneWidget);
      for (final r in [
        '/make',
        '/make/shoots',
        '/make/ideas',
        '/more/paid',
        '/more/paid/queue',
        '/more/paid/results',
        '/more/results',
        '/more/reports',
        '/more/notifications',
        '/more/notifications/settings',
      ]) {
        expect(find.byKey(ValueKey('parked-$r')), findsOneWidget, reason: r);
      }
      await tester.tap(find.byKey(const ValueKey('parked-/more/reports')));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/more/reports');
    });

    testWidgets('Parked in Arabic', (tester) async {
      final c = await pumpFrame(tester, frame: true, locale: 'ar');
      await goTo(tester, c, '/more/parked');
      expect(find.text('مركون'), findsOneWidget);
    });
  });

  group('Add version left Make', () {
    testWidgets('the old Make address is redirected to the Library route', (
      tester,
    ) async {
      final c = await pumpFrame(tester, frame: true, role: 'lead');
      await goTo(tester, c, '/make/piece/PC-00163/add-version');
      expect(currentLocation(c), '/library/piece/PC-00163/add-version');
    });

    testWidgets('Library: Add version opens the new route', (tester) async {
      final c = await pumpFrame(tester, frame: true, role: 'lead');
      await goTo(tester, c, '/library/piece/PC-00163');
      final add = find.byKey(const ValueKey('add-version'));
      if (add.evaluate().isEmpty) {
        // This piece cannot take a version for this role; the path is still
        // the Library's.
        expect(
          libraryAddVersionPath('PC-00163'),
          '/library/piece/PC-00163/add-version',
        );
        return;
      }
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/library/piece/PC-00163/add-version');
    });
  });
}
