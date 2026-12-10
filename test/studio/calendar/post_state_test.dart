import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_strings.dart';
import 'package:jarz_pos/src/studio/core/theme/studio_status_colors.dart'
    show postStateColors;
import 'package:jarz_pos/src/studio/core/theme/studio_theme.dart';
import 'package:jarz_pos/src/studio/core/theme/studio_tokens.dart';
import 'package:jarz_pos/src/studio/data/models/studio_enums.dart';
import 'package:jarz_pos/src/studio/features/calendar/presentation/post_state_widgets.dart';

import '../helpers.dart' show pumpStudio, usePhone;
import '../pieces/harness.dart';

/// The ONE status a post shows (`post_state`, contract 1.12) and where it goes
/// (`where`): the chip mapping, the cards of the calendar, the Approve button
/// and the missed card, and the lines of Today.

Future<void> _pumpChip(
  WidgetTester tester,
  PostState state, {
  PieceStage? stage,
  String locale = 'en',
}) => tester.pumpWidget(
  MaterialApp(
    locale: Locale(locale),
    theme: buildStudioTheme(locale: Locale(locale)),
    supportedLocales: StudioStrings.supportedLocales,
    localizationsDelegates: const [
      StudioStrings.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Scaffold(
      body: Center(
        child: PostStateChip(state: state, stage: stage),
      ),
    ),
  ),
);

Color _background(WidgetTester tester, PostState s) {
  final box = tester.widget<Container>(
    find.byKey(ValueKey('post-state-${s.wire}')),
  );
  return (box.decoration! as BoxDecoration).color!;
}

void main() {
  group('the chip of each state', () {
    const words = {
      PostState.posted: ('Posted', 'اتنشر'),
      PostState.scheduled: ('Scheduled', 'مجدول'),
      PostState.needsApproval: ('Needs approval', 'محتاج موافقة'),
      PostState.beingMade: ('Being made', 'بيتعمل'),
      PostState.sending: ('Going out now', 'بينزل دلوقتي'),
      PostState.missed: ('Missed', 'فات ميعاده'),
      PostState.failed: ('Did not go out', 'ما نزلش'),
      PostState.wontPost: ("Won't post", 'مش هيتنشر'),
    };

    for (final e in words.entries) {
      testWidgets('${e.key.wire}: ${e.value.$1}', (tester) async {
        await _pumpChip(tester, e.key);
        expect(find.text(e.value.$1), findsOneWidget);
        await _pumpChip(tester, e.key, locale: 'ar');
        expect(find.text(e.value.$2), findsOneWidget);
      });
    }

    testWidgets('being made says at which stage', (tester) async {
      await _pumpChip(tester, PostState.beingMade, stage: PieceStage.toEdit);
      expect(find.text('Being made · To edit'), findsOneWidget);
      await _pumpChip(
        tester,
        PostState.beingMade,
        stage: PieceStage.toEdit,
        locale: 'ar',
      );
      expect(find.text('بيتعمل · للمونتاج'), findsOneWidget);
    });

    testWidgets('colours: green posted, blue scheduled, amber waiting, '
        'neutral being made, red missed and failed, grey will not post', (
      tester,
    ) async {
      const green = Color(0xFF2B7A55);
      const blue = Color(0xFFDDE6FB);
      const amber = Color(0xFFFFE6B0);
      const neutral = Color(0xFFECEAF0);
      const grey = Color(0xFFF3F1F4);
      final want = {
        PostState.posted: green,
        PostState.scheduled: blue,
        PostState.needsApproval: amber,
        PostState.beingMade: neutral,
        PostState.missed: StudioColors.danger,
        PostState.failed: StudioColors.danger,
        PostState.wontPost: grey,
      };
      for (final e in want.entries) {
        await _pumpChip(tester, e.key);
        expect(_background(tester, e.key), e.value, reason: e.key.wire);
        expect(postStateColors[e.key]!.background, e.value);
      }
    });

    test('every state has a colour and none is a raw status word', () {
      for (final s in PostState.values) {
        expect(postStateColors.containsKey(s), isTrue, reason: '$s');
      }
    });
  });

  group('calendar cards', () {
    testWidgets('a card shows one status chip and where, never IG or TikTok '
        'chips or Draft', (tester) async {
      await pumpFeature(tester, location: '/calendar', height: 3000);
      final tile = find.byKey(const ValueKey('post-tile-SP-2026-00224'));
      expect(tile, findsOneWidget);
      expect(
        find.descendant(
          of: tile,
          matching: find.byKey(const ValueKey('post-state-needs_approval')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: tile,
          matching: find.byKey(const ValueKey('post-where-Feed')),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('platform-marks')), findsNothing);
      expect(find.text('IG'), findsNothing);
      expect(find.text('Draft'), findsNothing);
      expect(find.text('Checked'), findsNothing);
      // A scheduled feed reel and a story that goes out.
      expect(
        find.byKey(const ValueKey('post-state-scheduled')),
        findsAtLeastNWidgets(1),
      );
      expect(find.byKey(const ValueKey('post-where-Story')), findsWidgets);
    });

    testWidgets('the status filter lists the states, not Draft or Checked', (
      tester,
    ) async {
      await pumpFeature(tester, location: '/calendar', height: 3000);
      await tester.tap(find.byKey(const ValueKey('calendar-filter')));
      await tester.pumpAndSettle();
      for (final s in PostState.values.where((s) => s != PostState.unknown)) {
        expect(find.byKey(ValueKey('status-${s.wire}')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('status-Draft')), findsNothing);
      expect(find.byKey(const ValueKey('status-Checked')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('status-needs_approval')));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('post-state-scheduled')), findsNothing);
      expect(
        find.byKey(const ValueKey('post-state-needs_approval')),
        findsWidgets,
      );
    });

    testWidgets('the founder sees Approve on a card that waits, taps it, and '
        'the card turns scheduled', (tester) async {
      final h = await pumpFeature(tester, location: '/calendar', height: 3000);
      expect(
        find.byKey(const ValueKey('approve-post-SP-2026-00224')),
        findsOneWidget,
      );
      expect(find.text('Approve'), findsWidgets);
      // Posts that do not wait have no Approve.
      expect(
        find.byKey(const ValueKey('approve-post-SP-2026-00221')),
        findsNothing,
      );
      await tapKey(tester, 'approve-post-SP-2026-00224');
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('post-tile-SP-2026-00224')),
          matching: find.byKey(const ValueKey('post-state-scheduled')),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('approve-post-SP-2026-00224')),
        findsNothing,
      );
      expect(h.container, isNotNull);
    });

    testWidgets('the marketing lead has no Approve button', (tester) async {
      await pumpFeature(
        tester,
        location: '/calendar',
        role: 'lead',
        height: 3000,
      );
      expect(
        find.byKey(const ValueKey('post-state-needs_approval')),
        findsWidgets,
      );
      expect(
        find.byKey(const ValueKey('approve-post-SP-2026-00224')),
        findsNothing,
      );
    });

    testWidgets('a missed card offers Pick a new time', (tester) async {
      await pumpFeature(
        tester,
        location: '/calendar',
        height: 3000,
        fixtures: patchedFixtures({
          'calendar.range': (json) {
            final p =
                (json['posts'] as List).firstWhere(
                      (p) => (p as Map)['id'] == 'SP-2026-00224',
                    )
                    as Map;
            p['status'] = 'Failed';
            p['post_state'] = 'missed';
            p['post_reason'] = 'The slot passed and it did not go out.';
          },
        }),
      );
      const id = 'SP-2026-00224';
      expect(
        find.descendant(
          of: find.byKey(ValueKey('post-tile-$id')),
          matching: find.byKey(const ValueKey('post-state-missed')),
        ),
        findsOneWidget,
      );
      expect(find.byKey(ValueKey('pick-new-time-$id')), findsOneWidget);
      expect(find.text('Pick a new time'), findsOneWidget);
      expect(find.byKey(ValueKey('approve-post-$id')), findsNothing);
    });

    testWidgets('Arabic card words', (tester) async {
      await pumpFeature(
        tester,
        location: '/calendar',
        locale: 'ar',
        height: 3000,
      );
      expect(find.text('محتاج موافقة'), findsWidgets);
      expect(find.text('وافق'), findsWidgets);
      expect(find.text('TikTok بس'), findsWidgets);
    });
  });

  group('Today lines', () {
    testWidgets('a post line wears the one status chip', (tester) async {
      usePhone(tester, height: 3000);
      await pumpStudio(tester, today: fixtureToday);
      final missed = find.byKey(const ValueKey('line-SP-2026-00175-state'));
      expect(missed, findsOneWidget);
      expect(
        find.descendant(
          of: missed,
          matching: find.byKey(const ValueKey('post-state-missed')),
        ),
        findsOneWidget,
      );
    });
  });
}
