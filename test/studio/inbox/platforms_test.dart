import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_strings.dart';
import 'package:jarz_pos/src/studio/core/theme/studio_theme.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/features/calendar/presentation/calendar_widgets.dart';
import 'package:jarz_pos/src/studio/features/inbox/presentation/approval_card.dart';
import 'package:jarz_pos/src/studio/shared/person_text.dart';

/// One post, two platforms: the approvals card words, the marks on a calendar
/// tile, and an older server that sends neither field.

ApproveCard _card(String versionId) {
  final page = ApproveCardPage.fromJson(
    jsonDecode(studioFixtures['inbox.to_approve']!) as Map<String, dynamic>,
  );
  return page.items.firstWhere((c) => c.version.id == versionId);
}

ApproveCard _with(
  ApproveCard c, {
  List<String>? platforms,
  Map<String, String>? status,
}) => c.copyWith(
  posts: [
    for (final p in c.posts)
      p.copyWith(
        platforms: platforms,
        platformStatus: status,
        slotTime: '2026-12-01T20:00:00+02:00',
      ),
  ],
);

Future<void> _pump(WidgetTester tester, Widget child, {String locale = 'en'}) {
  tester.view.physicalSize = const Size(900, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    ProviderScope(
      child: MaterialApp.router(
        locale: Locale(locale),
        theme: buildStudioTheme(locale: Locale(locale)),
        supportedLocales: StudioStrings.supportedLocales,
        localizationsDelegates: const [
          StudioStrings.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        routerConfig: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  Scaffold(body: SingleChildScrollView(child: child)),
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _approval(ApproveCard c, ApprovalCardMode mode) => ApprovalCard(
  key: ValueKey('approve-${c.version.id}'),
  card: c,
  now: DateTime(2026, 11, 27, 9),
  mode: mode,
);

String _t(WidgetTester t, String key) {
  final f = find.byKey(ValueKey(key));
  final w = t.widget(f);
  if (w is PersonText) return w.text;
  if (w is Text) return w.data!;
  return t
      .widget<PersonText>(
        find.descendant(of: f, matching: find.byType(PersonText)),
      )
      .text;
}

const _both = ['Instagram', 'TikTok'];

void main() {
  group('approvals card', () {
    testWidgets('both platforms: channel line and the approved words', (
      tester,
    ) async {
      final c = _with(
        _card('PC-00188-v1'),
        platforms: _both,
        status: {'Instagram': 'planned', 'TikTok': 'planned'},
      );
      await _pump(tester, _approval(c, ApprovalCardMode.approved));
      expect(_t(tester, 'card-channel'), 'Instagram feed reel + TikTok');
      expect(
        _t(tester, 'card-approved-note'),
        'Approved. Posts by itself Tue 1 Dec · 8:00 pm on Instagram and TikTok',
      );
    });

    testWidgets('TikTok by hand: Instagram by itself, TikTok by a person', (
      tester,
    ) async {
      final c = _with(
        _card('PC-00188-v1'),
        platforms: _both,
        status: {'Instagram': 'planned', 'TikTok': 'by hand'},
      );
      await _pump(tester, _approval(c, ApprovalCardMode.approved));
      final name = c.posts.first.assignee?.fullName;
      final who = name ?? 'the team';
      expect(
        _t(tester, 'card-approved-note'),
        'Approved. Posts by itself Tue 1 Dec · 8:00 pm on Instagram; TikTok: posted by hand by $who',
      );
    });

    testWidgets('TikTok failed: still goes to both, the card does not change', (
      tester,
    ) async {
      final c = _with(
        _card('PC-00188-v1'),
        platforms: _both,
        status: {'Instagram': 'planned', 'TikTok': 'failed'},
      );
      await _pump(tester, _approval(c, ApprovalCardMode.approved));
      expect(_t(tester, 'card-channel'), 'Instagram feed reel + TikTok');
      expect(
        _t(tester, 'card-approved-note'),
        contains('on Instagram and TikTok'),
      );
    });

    testWidgets('empty list (older server): exactly as before', (tester) async {
      final c = _with(_card('PC-00188-v1'), platforms: const [], status: null);
      await _pump(tester, _approval(c, ApprovalCardMode.approved));
      expect(_t(tester, 'card-channel'), 'Instagram feed reel');
      expect(
        _t(tester, 'card-approved-note'),
        'Approved. Posts by itself Tue 1 Dec · 8:00 pm on Instagram',
      );
    });

    testWidgets('missing fields (null) parse and behave as before', (
      tester,
    ) async {
      final json = jsonDecode(studioFixtures['inbox.to_approve']!) as Map;
      for (final it in json['items'] as List) {
        for (final p in it['posts'] as List) {
          (p as Map).remove('platforms');
          p.remove('platform_status');
        }
      }
      final page = ApproveCardPage.fromJson(json.cast<String, dynamic>());
      final c = page.items.firstWhere((x) => x.version.id == 'PC-00188-v1');
      expect(c.posts.first.platforms, isNull);
      await _pump(tester, _approval(c, ApprovalCardMode.waiting));
      expect(_t(tester, 'card-channel'), 'Instagram feed reel');
    });

    testWidgets('Arabic: both platforms and TikTok by hand', (tester) async {
      final both = _with(
        _card('PC-00188-v1'),
        platforms: _both,
        status: {'Instagram': 'planned', 'TikTok': 'planned'},
      );
      await _pump(
        tester,
        _approval(both, ApprovalCardMode.approved),
        locale: 'ar',
      );
      expect(
        _t(tester, 'card-approved-note'),
        endsWith('على Instagram و TikTok'),
      );
      expect(_t(tester, 'card-channel'), endsWith('+ TikTok'));

      final hand = _with(
        _card('PC-00188-v1'),
        platforms: _both,
        status: {'Instagram': 'planned', 'TikTok': 'by hand'},
      );
      await _pump(
        tester,
        _approval(hand, ApprovalCardMode.approved),
        locale: 'ar',
      );
      await tester.pumpAndSettle();
      final name = hand.posts.first.assignee?.fullName ?? 'الفريق';
      expect(
        _t(tester, 'card-approved-note'),
        endsWith('على Instagram؛ TikTok: هتتنشر بإيد $name'),
      );
    });
  });

  group('calendar tile: one status and where, no platform chips', () {
    PostSummary post(
      List<String>? platforms,
      Map<String, String>? status, {
      String? state = 'needs_approval',
      String? where = 'Feed',
    }) => PostSummary.fromJson({
      'id': 'SP-1',
      'title': 'A reel',
      'status': 'Draft',
      'caption_ready': true,
      'modified': '2026-11-27T09:00:00+02:00',
      'channel': 'Feed reel',
      'platforms': ?platforms,
      'platform_status': ?status,
      'post_state': ?state,
      'post_reason': ?(state == null
          ? null
          : 'Waiting for Approve on the piece'),
      'where': ?where,
    });

    testWidgets('a Feed post says Feed and wears no IG or TikTok chip', (
      tester,
    ) async {
      await _pump(
        tester,
        PostTile(
          post: post(_both, {'Instagram': 'posted', 'TikTok': 'failed'}),
        ),
      );
      expect(find.byType(PostTile), findsOneWidget);
      expect(find.byKey(const ValueKey('post-state-needs_approval')), findsOne);
      expect(find.byKey(const ValueKey('post-where-Feed')), findsOneWidget);
      expect(find.text('Feed'), findsOneWidget);
      expect(find.byKey(const ValueKey('platform-marks')), findsNothing);
      expect(find.byKey(const ValueKey('mark-Instagram-posted')), findsNothing);
      expect(find.byKey(const ValueKey('mark-TikTok-failed')), findsNothing);
      expect(find.text('IG'), findsNothing);
      expect(find.text('TikTok'), findsNothing);
      expect(find.text('Draft'), findsNothing);
    });

    testWidgets('Arabic words for the state and the label', (tester) async {
      await _pump(
        tester,
        PostTile(post: post(_both, null, where: 'Trial reel')),
        locale: 'ar',
      );
      expect(find.text('محتاج موافقة'), findsOneWidget);
      expect(find.text('Reel تجريبي'), findsOneWidget);
      expect(find.byKey(const ValueKey('platform-marks')), findsNothing);
    });

    testWidgets('an older server (no state, no where) draws neither', (
      tester,
    ) async {
      await _pump(
        tester,
        PostTile(post: post(null, null, state: null, where: null)),
      );
      expect(find.byType(PostTile), findsOneWidget);
      expect(find.textContaining('post-state'), findsNothing);
      expect(find.byKey(const ValueKey('post-where-Feed')), findsNothing);
      expect(find.text('Draft'), findsNothing);
    });
  });
}
