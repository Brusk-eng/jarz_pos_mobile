import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

const _id = '/pieces/PC-00163';

/// The piece fixture with the Reject button the founder's and the lead's piece
/// carries (the contract's sample shows the plain list).
Map<String, String> _withReject() => patchedFixtures({
  'pieces.get': (j) => (j['actions'] as List).add('reject'),
});

Future<void> _ask(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const ValueKey('ask-text')), text);
  await tester.tap(find.byKey(const ValueKey('ask-confirm')));
  await tester.pumpAndSettle();
}

Future<StudioTestHarness> _reject(
  WidgetTester tester, {
  String role = 'founder',
  String locale = 'en',
}) async {
  final h = await pumpFeature(
    tester,
    location: _id,
    role: role,
    locale: locale,
    height: 3500,
    fixtures: _withReject(),
  );
  await tapKey(tester, 'reject');
  await _ask(tester, 'Founder footage, never used');
  return h;
}

void main() {
  group('Reject on the piece page', () {
    for (final role in ['founder', 'lead']) {
      testWidgets('the $role gets Reject', (tester) async {
        await pumpFeature(
          tester,
          location: _id,
          role: role,
          height: 3500,
          fixtures: _withReject(),
        );
        expect(find.byKey(const ValueKey('reject')), findsOneWidget);
      });
    }

    testWidgets('a creator does not, even when the list offers it', (
      tester,
    ) async {
      await pumpFeature(
        tester,
        location: _id,
        role: 'creator',
        height: 3500,
        fixtures: _withReject(),
      );
      expect(find.byKey(const ValueKey('reject')), findsNothing);
      expect(find.byKey(const ValueKey('unreject')), findsNothing);
    });

    testWidgets('no Reject while the server does not offer it', (tester) async {
      await pumpFeature(tester, location: _id, height: 3500);
      expect(find.byKey(const ValueKey('reject')), findsNothing);
    });

    testWidgets('a reason is required, then it rejects and shows the banner', (
      tester,
    ) async {
      final h = await pumpFeature(
        tester,
        location: _id,
        height: 3500,
        fixtures: _withReject(),
      );
      await tapKey(tester, 'reject');
      // Empty: told to write it, nothing sent.
      await tester.tap(find.byKey(const ValueKey('ask-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Write the reason first.'), findsOneWidget);
      expect(h.api.calls, isNot(contains('pieces.reject')));
      await _ask(tester, 'Founder footage, never used');
      expect(h.api.calls, contains('pieces.reject'));
      expect(
        h.api.callLog.lastWhere((c) => c.key == 'pieces.reject').params,
        containsPair('reason', 'Founder footage, never used'),
      );
      expect(find.byKey(const ValueKey('rejected-banner')), findsOneWidget);
      expect(find.text('Founder footage, never used'), findsOneWidget);
      expect(find.byKey(const ValueKey('rejected-by')), findsOneWidget);
      // Terminal: no move, park or add-version buttons are drawn.
      expect(find.byKey(const ValueKey('park')), findsNothing);
      expect(find.byKey(const ValueKey('reject')), findsNothing);
    });

    testWidgets('only the founder can un-reject, with a reason', (
      tester,
    ) async {
      final h = await _reject(tester);
      expect(find.byKey(const ValueKey('unreject')), findsOneWidget);
      await tapKey(tester, 'unreject');
      await tester.tap(find.byKey(const ValueKey('ask-confirm')));
      await tester.pumpAndSettle();
      expect(find.text('Write the reason first.'), findsOneWidget);
      expect(h.api.calls, isNot(contains('pieces.unreject')));
      await _ask(tester, 'It was a mistake');
      expect(h.api.calls, contains('pieces.unreject'));
      expect(find.byKey(const ValueKey('rejected-banner')), findsNothing);
    });

    testWidgets('the lead rejects but cannot bring it back', (tester) async {
      await _reject(tester, role: 'lead');
      expect(find.byKey(const ValueKey('rejected-banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('unreject')), findsNothing);
    });

    testWidgets('the stage reads Rejected', (tester) async {
      await _reject(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('piece-stage')),
          matching: find.text('Rejected'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the stage reads مرفوضة in Arabic', (tester) async {
      await _reject(tester, locale: 'ar');
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('piece-stage')),
          matching: find.text('مرفوضة'),
        ),
        findsOneWidget,
      );
    });
  });

  group('The Rejected fold', () {
    testWidgets('Board: no fold while there is none', (tester) async {
      await pumpFeature(tester, height: 1000);
      expect(find.byKey(const ValueKey('board-tab-rejected')), findsNothing);
    });

    testWidgets('Board: the fold shows N, opens, and the pieces are dimmed', (
      tester,
    ) async {
      final h = await _reject(tester);
      h.router.go('/pieces');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('board-tab-rejected')), findsOneWidget);
      expect(find.text('Rejected 1'), findsOneWidget);
      await tapKey(tester, 'board-tab-rejected');
      // Folded: nothing is loaded yet.
      expect(find.byKey(const ValueKey('board-fold-rejected')), findsOneWidget);
      expect(
        h.api.callLog.where(
          (c) => c.key == 'pieces.list' && c.params['stage'] == 'Rejected',
        ),
        isEmpty,
      );
      expect(find.text('Rejected · 1'), findsOneWidget);
      await tapKey(tester, 'board-fold-rejected');
      expect(
        h.api.callLog.where(
          (c) => c.key == 'pieces.list' && c.params['stage'] == 'Rejected',
        ),
        isNotEmpty,
      );
      expect(
        find.byKey(const ValueKey('piece-dimmed-PC-00163')),
        findsOneWidget,
      );
      // A tap opens the piece.
      await tester.tap(find.byKey(const ValueKey('piece-card-PC-00163')));
      await tester.pumpAndSettle();
      expect(locationOf(h), _id);
    });

    testWidgets('List: hidden at 0', (tester) async {
      await pumpFeature(tester, height: 1600);
      await tapKey(tester, 'view-list');
      expect(find.textContaining('Rejected ·'), findsNothing);
    });

    testWidgets('List: "Rejected · 1" at the end, expands', (tester) async {
      final h = await _reject(tester);
      h.router.go('/pieces');
      await tester.pumpAndSettle();
      await tapKey(tester, 'view-list');
      expect(find.text('Rejected · 1'), findsOneWidget);
      expect(find.byKey(const ValueKey('rejected-list')), findsNothing);
      await tapKey(tester, 'rejected-group-pieces.list.rejected');
      expect(find.byKey(const ValueKey('rejected-list')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('piece-dimmed-PC-00163')),
        findsOneWidget,
      );
    });

    testWidgets('the fold is Arabic too', (tester) async {
      final h = await _reject(tester, locale: 'ar');
      h.router.go('/pieces');
      await tester.pumpAndSettle();
      await tapKey(tester, 'view-list');
      expect(find.text('مرفوضة · 1'), findsOneWidget);
    });
  });
}
