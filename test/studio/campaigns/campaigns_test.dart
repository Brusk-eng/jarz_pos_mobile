import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/config/studio_config.dart';
import 'package:jarz_pos/src/studio/core/frame/studio_frame.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_locale.dart';
import 'package:jarz_pos/src/studio/core/network/studio_api.dart';
import 'package:jarz_pos/src/studio/core/offline/kv_store.dart';
import 'package:jarz_pos/src/studio/core/router/studio_router.dart';
import 'package:jarz_pos/src/studio/data/fake/fake_studio_api.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';
import 'package:jarz_pos/src/studio/data/models/studio_enums.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/features/campaigns/campaigns_data.dart';
import 'package:jarz_pos/src/studio/features/library/library_query.dart';
import 'package:jarz_pos/src/studio/shared/media/studio_media_widgets.dart';
import 'package:jarz_pos/src/studio/studio_app.dart';

import '../helpers.dart';
import '../review/review_test_utils.dart' show VideoLog;

Finder _k(String key) => find.byKey(ValueKey(key));

Future<({ProviderContainer c, FakeStudioApi api})> _pump(
  WidgetTester tester,
  String location, {
  double width = 1536,
  double height = 2400,
  String role = 'founder',
  String locale = 'en',
  FakeStudioApi? fake,
  VideoLog? videos,
}) async {
  usePhone(tester, width: width, height: height);
  final api =
      fake ?? FakeStudioApi(role: role, delay: Duration.zero, serverLang: 'en');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        studioFakeProvider.overrideWithValue(true),
        studioApiProvider.overrideWithValue(api),
        studioKvStoreProvider.overrideWithValue(
          MemoryKvStore({'studio.lang.device': locale}),
        ),
        studioFakeRoleProvider.overrideWithValue(role),
        studioLocaleProvider.overrideWith((ref) => Locale(locale)),
        studioFrameOverrideProvider.overrideWithValue(true),
        if (videos != null)
          studioVideoControllerFactoryProvider.overrideWithValue(
            videos.factory,
          ),
      ],
      child: const StudioApp(),
    ),
  );
  await tester.pumpAndSettle();
  final c = ProviderScope.containerOf(tester.element(find.byType(StudioApp)));
  await goTo(tester, c, location);
  return (c: c, api: api);
}

Map<String, dynamic> _lastParams(FakeStudioApi api, String key) =>
    api.callLog.lastWhere((e) => e.key == key).params;

CampaignPiece _p(
  String id, {
  String? idea,
  int? round,
  bool waiting = false,
  ReviewOutcome? outcome,
  bool posted = false,
  bool inAds = false,
  String? parked,
}) => CampaignPiece(
  id: id,
  title: id,
  format: PieceFormat.reel,
  stage: PieceStage.inReview,
  ideaGroup: idea,
  waiting: waiting,
  posted: posted,
  inAds: inAds,
  parked: parked,
  currentVersion: CampaignVersion(
    id: '$id-v1',
    number: 1,
    round: round,
    outcome: outcome,
  ),
);

Map<String, dynamic> _media(String id, {bool video = true}) => {
  'id': id,
  'kind': video ? 'video' : 'image',
  'thumb_url': null,
  'poster_url': null,
  'feed_url': null,
  'url': 'https://cdn.example.test/$id.${video ? 'mp4' : 'jpg'}',
  'width': 1080,
  'height': 1920,
  'duration_s': video ? 14.0 : null,
};

/// The Carrot tease shape: T1 with three hooks, T2 with one cut, and one
/// carousel of three slides that belongs to no idea.
class _LookApi extends FakeStudioApi {
  _LookApi({super.role = 'founder', this.decided = const {}, this.problem})
    : super(delay: Duration.zero, serverLang: 'en');

  /// Pieces that no longer wait when the page opens.
  final Set<String> decided;

  /// Why Approve is off, on every version.
  final String? problem;

  /// The review writes as sent: `approve A1-v1`, `fix A1-v1 <reason>`.
  final List<String> sent = [];
  final Set<String> _done = {};
  bool failOnce = false;

  /// How many reads of the carousel's slides fail first.
  int slidesFail = 0;

  /// Holds the next review write until completed.
  Completer<void>? hold;

  /// The version A1 is on.
  String a1 = 'A1-v1';

  Map<String, dynamic> _piece(
    String id, {
    String? idea,
    String? hook,
    String format = 'reel',
  }) => {
    'id': id,
    'title': 'Cut $id',
    'format': format,
    'flavour': null,
    'idea_group': idea,
    'hook': hook,
    'stage': 'In review',
    'use': 'Feed + paid',
    'parked': null,
    'rejected': null,
    'current_version': {
      'id': id == 'A1' ? a1 : '$id-v1',
      'number': 1,
      'round': 1,
      'thumb': _media(
        id == 'A1' && a1 != 'A1-v1' ? 'M-$a1' : 'M-$id',
        video: format == 'reel',
      ),
      'outcome': null,
    },
    'waiting': !decided.contains(id) && !_done.contains('$id-v1'),
    'posted': false,
    'in_ads': false,
    'sell': null,
  };

  @override
  Future<dynamic> call(
    String method, {
    Map<String, dynamic>? params,
    bool get = false,
  }) async {
    final version = '${params?['version_id']}';
    for (final w in ['approve', 'fix', 'clear_review']) {
      if (!method.endsWith('versions.$w')) continue;
      await hold?.future;
      if (failOnce) {
        failOnce = false;
        throw const StudioUnknownError('failed');
      }
      sent.add([w, version, ?params?['reason']].join(' '));
      w == 'clear_review' ? _done.remove(version) : _done.add(version);
      return super.call(
        'jarz_social.api.studio.versions.get',
        params: {'version_id': version},
        get: true,
      );
    }
    if (method.endsWith('versions.get') && version == 'C1-v1') {
      if (slidesFail > 0) {
        slidesFail--;
        throw const StudioUnknownError('failed');
      }
    }
    final d = await super.call(method, params: params, get: get);
    if (method.endsWith('review.item')) {
      final m = Map<String, dynamic>.from(d as Map);
      final v = Map<String, dynamic>.from(m['version'] as Map);
      return {
        ...m,
        'posts': <dynamic>[],
        'needs_hard_yes': false,
        'hard_yes_reason': null,
        'approve_problems': [
          if (problem != null) {'code': 'waiting_for_judge', 'line': problem},
        ],
        'version': {
          ...v,
          'id': version,
          'actions': ['approve', 'fix', 'comment'],
        },
      };
    }
    if (method.endsWith('campaigns.get')) {
      return {
        ...Map<String, dynamic>.from(d as Map),
        'rounds': [1],
        'pieces': [
          _piece('A1', idea: 'T1', hook: 'h1'),
          _piece('A2', idea: 'T1', hook: 'h2'),
          _piece('A3', idea: 'T1', hook: 'h3'),
          _piece('B1', idea: 'T2', hook: 'h1'),
          _piece('C1', format: 'carousel'),
        ],
      };
    }
    if (method.endsWith('versions.get') && params?['version_id'] == 'C1-v1') {
      return {
        ...Map<String, dynamic>.from(d as Map),
        'id': 'C1-v1',
        'frames': <dynamic>[],
        'files': [
          for (var i = 1; i <= 3; i++)
            {
              ...Map<String, dynamic>.from((d['files'] as List).first as Map),
              'position': i,
              'media': _media(i == 1 ? 'M-C1' : 'M-C1-$i', video: false),
            },
        ],
      };
    }
    return d;
  }
}

void main() {
  group('logic', () {
    test('pieces group by idea in order, loose ones last, round filters', () {
      final pieces = [
        _p('A', idea: 'Pour', round: 1),
        _p('B', round: 2),
        _p('C', idea: 'Pour', round: 2),
        _p('D', idea: 'Spoon', round: 2),
      ];
      final all = groupByIdea(pieces);
      expect([for (final g in all) g.name], ['Pour', 'Spoon', null]);
      expect([for (final p in all.first.pieces) p.id], ['A', 'C']);
      final r2 = groupByIdea(pieces, round: 2);
      expect([for (final g in r2) g.name], ['Pour', 'Spoon', null]);
      expect([for (final p in r2.first.pieces) p.id], ['C']);
      expect(groupByIdea(pieces, round: 3), isEmpty);
    });

    test('a piece reads its state from the flags and the outcome', () {
      expect(
        campaignPieceState(_p('a', waiting: true)),
        CampaignPieceState.waiting,
      );
      expect(
        campaignPieceState(_p('a', outcome: ReviewOutcome.fix)),
        CampaignPieceState.sentBack,
      );
      expect(
        campaignPieceState(_p('a', outcome: ReviewOutcome.approved)),
        CampaignPieceState.approved,
      );
      expect(
        campaignPieceState(
          _p('a', posted: true, outcome: ReviewOutcome.approved),
        ),
        CampaignPieceState.posted,
      );
      expect(
        campaignPieceState(_p('a', posted: true, inAds: true)),
        CampaignPieceState.inAds,
      );
      expect(
        campaignPieceState(_p('a', parked: 'Campaign closed: not used')),
        CampaignPieceState.parked,
      );
    });

    test('the campaigns view keeps its list state in the address', () {
      const q = LibraryQuery(
        view: LibraryView.campaigns,
        campaignsDone: true,
        campaignKind: 'Launch',
        q: 'carrot',
      );
      final back = LibraryQuery.fromUri(Uri.parse(q.toLocation()));
      expect(back, q);
      expect(
        const LibraryQuery(view: LibraryView.campaigns).toLocation(),
        '/library?view=campaigns',
      );
      expect(
        const LibraryQuery(campaignId: 'CMP-00001').toLocation(pieceId: 'PC-1'),
        '/library/piece/PC-1?campaign=CMP-00001',
      );
    });

    test('the contract samples read: list, get, similar, topics', () {
      Map<String, dynamic> fx(String k) =>
          jsonDecode(studioFixtures[k]!) as Map<String, dynamic>;
      final list = CampaignList.fromJson(fx('campaigns.list'));
      final r = list.items.first;
      expect(r.noDate, isTrue);
      expect(r.kind, StudioCampaignKind.launch);
      expect(r.status, StudioCampaignStatus.inReview);
      expect(r.flavour?.name, 'Carrot Cheesecake');
      expect(r.owner?.fullName, 'Ali');
      expect(r.launch?.id, 'MOM-00031');
      expect(r.totals.waiting, 1);
      expect(r.totals.ideaGroups, 2);
      expect(list.nextCursor, isNotNull);
      final c = Campaign.fromJson(fx('campaigns.get'));
      expect(c.rounds, [1, 2]);
      expect(c.pieces.first.hook, 'h1');
      expect(c.pieces.first.currentVersion?.round, 2);
      expect(c.shoots.first.title, 'Carrot launch shoot');
      expect(
        CampaignSimilar.fromJson(fx('campaigns.create.similar')).similar,
        hasLength(1),
      );
      final topics = CampaignTopics.fromJson(fx('campaigns.topics'));
      expect(topics.kinds, hasLength(6));
      expect(topics.topics, contains('One-offs'));
    });

    test('a piece wire carries campaign and hook_no, not a new hook', () {
      final p = StudioPiece.fromJson(
        jsonDecode(studioFixtures['pieces.get']!) as Map<String, dynamic>,
      );
      expect(p.campaign, isNotNull);
      expect(p.campaignTitle, isNotNull);
      expect(p.hookNo, isNotNull);
    });
  });

  group('the list', () {
    testWidgets('Library has a Pieces | Campaigns switch', (tester) async {
      final r = await _pump(tester, '/library');
      expect(_k('library-section'), findsOneWidget);
      await tester.tap(_k('library-section-campaigns'));
      await tester.pumpAndSettle();
      expect(currentLocation(r.c), '/library?view=campaigns');
      expect(_k('campaign-card-CMP-00001'), findsOneWidget);
      await tester.tap(_k('library-section-pieces'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 10));
      expect(currentLocation(r.c), '/library');
    });

    testWidgets('Active and Done chips, no date pill, waiting count', (
      tester,
    ) async {
      final r = await _pump(tester, '/library?view=campaigns');
      // Active: the two open campaigns, newest activity first.
      expect(_k('campaign-card-CMP-00001'), findsOneWidget);
      expect(_k('campaign-card-CMP-00002'), findsOneWidget);
      expect(_k('campaign-card-CMP-00003'), findsNothing);
      // The gold pill says why a launch has no date.
      expect(
        find.descendant(
          of: _k('campaign-card-CMP-00001'),
          matching: find.text('On hold: no date'),
        ),
        findsOneWidget,
      );
      expect(_k('campaign-nodate-CMP-00002'), findsOneWidget);
      // Status pill and what waits.
      expect(_k('campaign-status-CMP-00001'), findsOneWidget);
      expect(
        tester.widget<Text>(_k('campaign-waiting-CMP-00001')).data,
        '1 waiting for you',
      );
      expect(_k('campaign-waiting-CMP-00002'), findsNothing);
      expect(
        tester
            .widget<LinearProgressIndicator>(_k('campaign-progress-CMP-00001'))
            .value,
        0.75,
      );
      // Done.
      await tester.tap(_k('campaigns-chip-done'));
      await tester.pumpAndSettle();
      expect(currentLocation(r.c), '/library?view=campaigns&cs=done');
      expect(_k('campaign-card-CMP-00003'), findsOneWidget);
      expect(_k('campaign-card-CMP-00001'), findsNothing);
      expect(_k('campaign-nodate-CMP-00003'), findsNothing);
    });

    testWidgets('the kind filter and search narrow the list', (tester) async {
      final r = await _pump(tester, '/library?view=campaigns');
      await tester.tap(_k('campaigns-kind'));
      await tester.pumpAndSettle();
      await tester.tap(_k('campaigns-kind-1')); // Tease
      await tester.pumpAndSettle();
      expect(currentLocation(r.c), '/library?view=campaigns&ck=Tease');
      expect(_k('campaign-card-CMP-00002'), findsOneWidget);
      expect(_k('campaign-card-CMP-00001'), findsNothing);
      await tester.tap(_k('campaigns-kind'));
      await tester.pumpAndSettle();
      await tester.tap(_k('campaigns-kind-all'));
      await tester.pumpAndSettle();
      await tester.enterText(_k('library-search'), 'carrot');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(currentLocation(r.c), '/library?view=campaigns&q=carrot');
      expect(_k('campaign-card-CMP-00001'), findsOneWidget);
      expect(_k('campaign-card-CMP-00002'), findsNothing);
    });

    testWidgets('Arabic wording', (tester) async {
      await _pump(tester, '/library?view=campaigns', locale: 'ar');
      expect(find.text('الحملات'), findsWidgets);
      expect(find.text('مستني ميعاد'), findsWidgets);
      expect(find.text('حملة جديدة'), findsOneWidget);
    });
  });

  group('the campaign page', () {
    testWidgets('a card opens the detail beside the list', (tester) async {
      final r = await _pump(tester, '/library?view=campaigns');
      await tester.tap(_k('campaign-open-CMP-00001'));
      await tester.pumpAndSettle();
      expect(
        currentLocation(r.c),
        '/library/campaign/CMP-00001?view=campaigns',
      );
      expect(_k('tab-workspace-wide'), findsNothing);
      expect(_k('campaign-detail-title'), findsOneWidget);
      // The list is still there.
      expect(_k('campaign-card-CMP-00002'), findsOneWidget);
      // Facts, the step strip with the current step marked.
      expect(_k('campaign-facts'), findsOneWidget);
      expect(find.text('Jarz/Shoots/Carrot launch'), findsOneWidget);
      expect(_k('campaign-step-current'), findsOneWidget);
      expect(
        find.descendant(
          of: _k('campaign-step-current'),
          matching: find.text('In review'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('pieces group by idea with hook chips and status lines', (
      tester,
    ) async {
      await _pump(tester, '/library/campaign/CMP-00001?view=campaigns');
      expect(_k('campaign-group-Pour reveal'), findsOneWidget);
      expect(_k('campaign-group-Spoon through'), findsOneWidget);
      expect(_k('campaign-group-First bite'), findsOneWidget);
      expect(
        find.descendant(
          of: _k('campaign-piece-hook-PC-00163'),
          matching: find.text('h1'),
        ),
        findsOneWidget,
      );
      expect(_k('campaign-piece-hook-PC-00371'), findsNothing);
      String status(String id) =>
          tester.widget<Text>(_k('campaign-piece-status-$id')).data!;
      expect(status('PC-00163'), 'Waiting for you');
      expect(status('PC-00500'), 'Approved');
      expect(status('PC-00380'), 'In ads');
    });

    testWidgets('round chips filter the pieces', (tester) async {
      await _pump(tester, '/library/campaign/CMP-00001?view=campaigns');
      expect(_k('campaign-round-all'), findsOneWidget);
      expect(_k('campaign-round-1'), findsOneWidget);
      expect(_k('campaign-round-2'), findsOneWidget);
      expect(_k('campaign-piece-PC-00163'), findsOneWidget);
      await tester.tap(_k('campaign-round-1'));
      await tester.pumpAndSettle();
      expect(_k('campaign-piece-PC-00500'), findsOneWidget);
      expect(_k('campaign-piece-PC-00380'), findsOneWidget);
      expect(_k('campaign-piece-PC-00163'), findsNothing);
      expect(_k('campaign-piece-PC-00371'), findsNothing);
      await tester.tap(_k('campaign-round-2'));
      await tester.pumpAndSettle();
      expect(_k('campaign-piece-PC-00163'), findsOneWidget);
      expect(_k('campaign-piece-PC-00371'), findsOneWidget);
      expect(_k('campaign-piece-PC-00500'), findsNothing);
      await tester.tap(_k('campaign-round-all'));
      await tester.pumpAndSettle();
      expect(_k('campaign-piece-PC-00500'), findsOneWidget);
    });

    testWidgets('Review this campaign goes to the filtered queue', (
      tester,
    ) async {
      final r = await _pump(
        tester,
        '/library/campaign/CMP-00001?view=campaigns',
      );
      expect(find.text('Review this campaign (1)'), findsOneWidget);
      await tester.tap(_k('campaign-review'));
      await tester.pumpAndSettle();
      expect(
        currentLocation(r.c),
        startsWith('/review?queue=approve&campaign=CMP-00001'),
      );
    });

    testWidgets('a piece opens the existing panel and keeps the campaign', (
      tester,
    ) async {
      final r = await _pump(
        tester,
        '/library/campaign/CMP-00001?view=campaigns',
      );
      await tester.tap(_k('campaign-piece-open-PC-00163'));
      await tester.pumpAndSettle();
      expect(
        currentLocation(r.c),
        '/library/piece/PC-00163?campaign=CMP-00001',
      );
      expect(_k('tab-workspace-panel'), findsOneWidget);
      // The list shows only this campaign's pieces, under a removable chip.
      expect(_k('library-campaign-chip'), findsOneWidget);
      expect(_k('library-card-PC-00380'), findsOneWidget);
      expect(_k('library-card-PC-00163'), findsOneWidget);
      expect(_k('library-card-PC-00371'), findsOneWidget);
      // Another campaign's piece is not in it.
      expect(_k('library-card-PC-00379'), findsNothing);
    });

    testWidgets('Close asks, and sends mark_rest_not_used when ticked', (
      tester,
    ) async {
      final r = await _pump(
        tester,
        '/library/campaign/CMP-00001?view=campaigns',
      );
      await tester.tap(_k('campaign-close'));
      await tester.pumpAndSettle();
      expect(_k('campaign-close-dialog'), findsOneWidget);
      // Cancel changes nothing.
      await tester.tap(_k('campaign-close-cancel'));
      await tester.pumpAndSettle();
      expect(r.api.calls.contains('campaigns.close'), isFalse);
      await tester.tap(_k('campaign-close'));
      await tester.pumpAndSettle();
      expect(find.text('Mark the rest Not used'), findsOneWidget);
      await tester.tap(_k('campaign-mark-rest'));
      await tester.pumpAndSettle();
      await tester.tap(_k('campaign-close-confirm'));
      await tester.pumpAndSettle();
      final p = _lastParams(r.api, 'campaigns.close');
      expect(p['campaign_id'], 'CMP-00001');
      expect(p['mark_rest_not_used'], true);
      expect(p['request_id'], isNotEmpty);
      // It is Done now: no Close, the founder can Reopen.
      expect(_k('campaign-close'), findsNothing);
      expect(_k('campaign-reopen'), findsOneWidget);
    });

    testWidgets('Close without the tick does not send it', (tester) async {
      final r = await _pump(
        tester,
        '/library/campaign/CMP-00001?view=campaigns',
      );
      await tester.tap(_k('campaign-close'));
      await tester.pumpAndSettle();
      await tester.tap(_k('campaign-close-confirm'));
      await tester.pumpAndSettle();
      expect(
        _lastParams(r.api, 'campaigns.close').containsKey('mark_rest_not_used'),
        isFalse,
      );
    });

    testWidgets('only the founder can Reopen; the lead can still Close', (
      tester,
    ) async {
      final f = await _pump(
        tester,
        '/library/campaign/CMP-00003?view=campaigns&cs=done',
      );
      expect(_k('campaign-reopen'), findsOneWidget);
      await tester.tap(_k('campaign-reopen'));
      await tester.pumpAndSettle();
      expect(f.api.calls.contains('campaigns.reopen'), isTrue);
      expect(_k('campaign-reopen'), findsNothing);
      expect(_k('campaign-close'), findsOneWidget);
    });

    testWidgets('a lead cannot Reopen', (tester) async {
      await _pump(
        tester,
        '/library/campaign/CMP-00003?view=campaigns&cs=done',
        role: 'lead',
      );
      expect(_k('campaign-detail-title'), findsOneWidget);
      expect(_k('campaign-reopen'), findsNothing);
      expect(_k('campaign-close'), findsNothing);
    });

    testWidgets('a creator sees no Close, Edit, New or Review', (tester) async {
      await _pump(
        tester,
        '/library/campaign/CMP-00001?view=campaigns',
        role: 'creator',
      );
      expect(_k('campaign-detail-title'), findsOneWidget);
      expect(_k('campaign-close'), findsNothing);
      expect(_k('campaign-review'), findsNothing);
      expect(_k('panel-edit'), findsNothing);
      expect(_k('campaign-new'), findsNothing);
    });

    testWidgets('the pencil edits drive folder and note', (tester) async {
      final r = await _pump(
        tester,
        '/library/campaign/CMP-00001?view=campaigns',
      );
      await tester.tap(_k('panel-edit'));
      await tester.pumpAndSettle();
      expect(_k('campaign-edit-dialog'), findsOneWidget);
      await tester.enterText(_k('campaign-edit-folder'), 'Jarz/Raw/Carrot');
      await tester.tap(_k('campaign-edit-save'));
      await tester.pumpAndSettle();
      final p = _lastParams(r.api, 'campaigns.update');
      expect(p['campaign_id'], 'CMP-00001');
      expect((p['fields'] as Map)['drive_folder'], 'Jarz/Raw/Carrot');
      expect((p['fields'] as Map).containsKey('note'), isFalse);
      expect(find.text('Jarz/Raw/Carrot'), findsOneWidget);
    });

    testWidgets('a phone: the campaign is a full page with Back', (
      tester,
    ) async {
      await _pump(tester, '/library?view=campaigns', width: 390, height: 2400);
      await tester.tap(_k('campaign-open-CMP-00001'));
      await tester.pumpAndSettle();
      expect(_k('campaign-detail-title'), findsOneWidget);
      expect(_k('campaign-card-CMP-00002'), findsNothing);
      await tester.tap(_k('panel-back'));
      await tester.pumpAndSettle();
      expect(_k('campaign-detail-title'), findsNothing);
      expect(_k('campaign-card-CMP-00002'), findsOneWidget);
    });
  });

  group('the quick look', () {
    const page = '/library/campaign/CMP-00001?view=campaigns';
    String counter(WidgetTester tester) =>
        tester.widget<Text>(_k('viewer-counter')).data!;
    String title(WidgetTester tester) =>
        tester.widget<Text>(_k('look-title')).data!;
    List<String> playing(VideoLog v) => [
      for (final c in v.live)
        if (c.playing) Uri.parse(c.dataSource).pathSegments.last,
    ];

    Future<({ProviderContainer c, VideoLog v})> open(
      WidgetTester tester,
      String piece, {
      double width = 390,
      double height = 2400,
      String locale = 'en',
      _LookApi? api,
      String role = 'founder',
    }) async {
      final v = VideoLog();
      final r = await _pump(
        tester,
        page,
        width: width,
        height: height,
        locale: locale,
        role: role,
        fake: api ?? _LookApi(),
        videos: v,
      );
      await tester.scrollUntilVisible(
        _k('campaign-piece-play-$piece'),
        200,
        scrollable: find
            .descendant(
              of: _k('campaign-body'),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(_k('campaign-piece-play-$piece'));
      await tester.pumpAndSettle();
      return (c: r.c, v: v);
    }

    testWidgets('one press on the picture plays the video', (tester) async {
      final r = await open(tester, 'A2');
      expect(playing(r.v), ['M-A2.mp4']);
      expect(title(tester), 'Cut A2');
      expect(counter(tester), '2 of 5');
      await tester.tap(_k('viewer-close'));
      await tester.pumpAndSettle();
      expect(_k('campaign-detail-title'), findsOneWidget);
      expect(currentLocation(r.c), page);
    });

    testWidgets('a swipe goes to the next cut, across ideas', (tester) async {
      final r = await open(tester, 'A3');
      expect(_k('look-hooks'), findsOneWidget);
      await tester.fling(_k('viewer-pages'), const Offset(-300, 0), 1500);
      await tester.pumpAndSettle();
      expect(title(tester), 'Cut B1');
      expect(playing(r.v), ['M-B1.mp4']);
      // Alone in its idea: no hooks to pick from.
      expect(_k('look-hooks'), findsNothing);
      await tester.fling(_k('viewer-pages'), const Offset(300, 0), 1500);
      await tester.pumpAndSettle();
      expect(title(tester), 'Cut A3');
      expect(playing(r.v), ['M-A3.mp4']);
    });

    testWidgets('the hooks of the idea switch in one press', (tester) async {
      final r = await open(tester, 'A1');
      for (final id in ['A1', 'A2', 'A3']) {
        expect(_k('look-hook-$id'), findsOneWidget);
      }
      expect(_k('look-hook-B1'), findsNothing);
      await tester.tap(_k('look-hook-A3'));
      await tester.pumpAndSettle();
      expect(title(tester), 'Cut A3');
      expect(playing(r.v), ['M-A3.mp4']);
      await tester.tap(_k('look-hook-A2'));
      await tester.pumpAndSettle();
      expect(playing(r.v), ['M-A2.mp4']);
    });

    testWidgets('sound off stays off on the next video', (tester) async {
      final r = await open(tester, 'A1');
      expect(r.v.live.firstWhere((c) => c.playing).volume, 1);
      await tester.tap(_k('video-mute').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(_k('look-hook-A2'));
      await tester.pumpAndSettle();
      expect(r.v.live.firstWhere((c) => c.playing).volume, 0);
    });

    testWidgets('Details opens the piece; Back returns to the video', (
      tester,
    ) async {
      final r = await open(tester, 'A1');
      await tester.tap(_k('look-hook-A2'));
      await tester.pumpAndSettle();
      await tester.tap(_k('look-details'));
      await tester.pumpAndSettle();
      // A push: the pushed page's own address.
      expect(
        r.c.read(studioRouterProvider).state.uri.toString(),
        '/library/piece/A2?campaign=CMP-00001',
      );
      expect(_k('viewer-pages'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(title(tester), 'Cut A2');
      // And closing it is the campaign page, not the piece again.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_k('viewer-pages'), findsNothing);
      expect(currentLocation(r.c), page);
    });

    testWidgets('leaving Details for another tab does not reopen the look', (
      tester,
    ) async {
      final r = await open(tester, 'A1');
      await tester.tap(_k('look-details'));
      await tester.pumpAndSettle();
      await goTo(tester, r.c, '/today');
      expect(_k('viewer-pages'), findsNothing);
      expect(currentLocation(r.c), '/today');
    });

    testWidgets('a carousel swipes through all its slides', (tester) async {
      final r = await open(tester, 'B1');
      expect(counter(tester), '4 of 5');
      final seen = <String>[];
      for (var i = 0; i < 3; i++) {
        await tester.fling(_k('viewer-pages'), const Offset(-300, 0), 1500);
        await tester.pumpAndSettle();
        seen.add(counter(tester));
      }
      expect(seen, [
        '5 of 5 · slide 1 of 3',
        '5 of 5 · slide 2 of 3',
        '5 of 5 · slide 3 of 3',
      ]);
      expect(playing(r.v), isEmpty);
    });

    testWidgets('wide: Details opens the panel beside the list', (
      tester,
    ) async {
      final r = await open(tester, 'A1', width: 1536);
      await tester.tap(_k('look-details'));
      await tester.pumpAndSettle();
      expect(currentLocation(r.c), '/library/piece/A1?campaign=CMP-00001');
      expect(_k('tab-workspace-panel'), findsOneWidget);
    });

    testWidgets('Approve is one press, then the next waiting cut plays', (
      tester,
    ) async {
      final api = _LookApi(decided: {'A2'});
      final r = await open(tester, 'A1', api: api);
      await tester.tap(_k('look-approve'));
      await tester.pumpAndSettle();
      expect(api.sent, ['approve A1-v1']);
      // A2 is decided already: on to A3.
      expect(title(tester), 'Cut A3');
      expect(playing(r.v), ['M-A3.mp4']);
      // The toast floats above the buttons.
      expect(_k('look-approve').hitTestable(), findsOneWidget);
      // A decided piece has no buttons.
      await tester.tap(_k('look-hook-A1'));
      await tester.pumpAndSettle();
      expect(_k('look-approve'), findsNothing);
      expect(_k('look-send-back'), findsNothing);
    });

    testWidgets('Undo puts it back and returns to it', (tester) async {
      final api = _LookApi();
      await open(tester, 'A1', api: api);
      await tester.tap(_k('look-approve'));
      await tester.pumpAndSettle();
      expect(title(tester), 'Cut A2');
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(api.sent, ['approve A1-v1', 'clear_review A1-v1']);
      expect(title(tester), 'Cut A1');
      expect(_k('look-approve'), findsOneWidget);
    });

    testWidgets('Send back asks for the reason first', (tester) async {
      final api = _LookApi();
      await open(tester, 'A1', api: api);
      await tester.tap(_k('look-send-back'));
      await tester.pumpAndSettle();
      await tester.tap(_k('send-back-confirm'));
      await tester.pumpAndSettle();
      expect(api.sent, isEmpty);
      await tester.enterText(_k('send-back-reason'), 'Shorter hook');
      await tester.tap(_k('send-back-confirm'));
      await tester.pumpAndSettle();
      expect(api.sent, ['fix A1-v1 Shorter hook']);
      expect(title(tester), 'Cut A2');
    });

    testWidgets('a failed Approve stays on the video and can be retried', (
      tester,
    ) async {
      final api = _LookApi()..failOnce = true;
      await open(tester, 'A1', api: api);
      await tester.tap(_k('look-approve'));
      await tester.pumpAndSettle();
      expect(api.sent, isEmpty);
      expect(title(tester), 'Cut A1');
      await tester.tap(_k('look-approve'));
      await tester.pumpAndSettle();
      expect(api.sent, ['approve A1-v1']);
    });

    testWidgets('Approve is off with the reason; Send back still works', (
      tester,
    ) async {
      final api = _LookApi(problem: 'Waiting for the sell judge');
      await open(tester, 'A1', api: api);
      expect(find.text('Waiting for the sell judge'), findsOneWidget);
      await tester.tap(_k('look-approve'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(api.sent, isEmpty);
      expect(
        tester.widget<ButtonStyleButton>(_k('look-send-back')).enabled,
        isTrue,
      );
    });

    testWidgets('the last one stays put', (tester) async {
      final api = _LookApi(decided: {'A2', 'A3', 'B1', 'C1'});
      await open(tester, 'A1', api: api);
      await tester.tap(_k('look-approve'));
      await tester.pumpAndSettle();
      expect(title(tester), 'Cut A1');
      expect(_k('look-approve'), findsNothing);
    });

    testWidgets('a carousel is approved only once every slide is there', (
      tester,
    ) async {
      final api = _LookApi()..slidesFail = 1;
      await open(tester, 'C1', api: api);
      expect(counter(tester), '5 of 5');
      expect(_k('look-approve'), findsNothing);
      await tester.tap(_k('look-decision-retry'));
      await tester.pumpAndSettle();
      expect(counter(tester), '5 of 5 · slide 1 of 3');
      await tester.tap(_k('look-approve'));
      await tester.pumpAndSettle();
      expect(api.sent, ['approve C1-v1']);
    });

    testWidgets('the Undo toast goes away by itself', (tester) async {
      await open(tester, 'A1');
      await tester.tap(_k('look-approve'));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsOneWidget);
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('closed before the answer: it still says how it went', (
      tester,
    ) async {
      for (final fail in [false, true]) {
        final api = _LookApi()
          ..hold = Completer<void>()
          ..failOnce = fail;
        await open(tester, 'A1', api: api);
        await tester.tap(_k('look-approve'));
        await tester.pump();
        await tester.tap(_k('viewer-close'));
        await tester.pump(const Duration(seconds: 1));
        api.hold!.complete();
        await tester.pumpAndSettle();
        expect(_k('viewer-pages'), findsNothing);
        expect(find.text('Undo'), fail ? findsNothing : findsOneWidget);
        expect(find.byType(SnackBar), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }
    });

    testWidgets('Back from Details shows the new version', (tester) async {
      final api = _LookApi();
      final r = await open(tester, 'A1', api: api);
      await tester.tap(_k('look-details'));
      await tester.pumpAndSettle();
      api.a1 = 'A1-v2';
      r.c.invalidate(campaignProvider);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(playing(r.v), ['M-A1-v2.mp4']);
      await tester.tap(_k('look-approve'));
      await tester.pumpAndSettle();
      expect(api.sent, ['approve A1-v2']);
    });

    testWidgets('a creator gets no decision buttons', (tester) async {
      final api = _LookApi(role: 'creator');
      await open(tester, 'A1', api: api, role: 'creator');
      expect(title(tester), 'Cut A1');
      expect(_k('look-approve'), findsNothing);
      expect(_k('look-send-back'), findsNothing);
      expect(api.calls, isNot(contains('review.item')));
    });

    for (final lang in ['en', 'ar']) {
      testWidgets('fits a small phone in $lang', (tester) async {
        await open(tester, 'A1', width: 360, height: 740, locale: lang);
        expect(tester.takeException(), isNull);
        for (final k in [
          'look-details',
          'look-hook-A3',
          'viewer-close',
          'look-approve',
          'look-send-back',
        ]) {
          expect(_k(k).hitTestable(), findsOneWidget);
        }
      });
    }
  });

  group('a new campaign', () {
    Future<void> fill(WidgetTester tester, String topic, String kind) async {
      await tester.tap(_k('campaign-new-topic'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(topic).last);
      await tester.pumpAndSettle();
      await tester.tap(_k('campaign-new-kind'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(kind).last);
      await tester.pumpAndSettle();
    }

    testWidgets('a new topic is created and opened', (tester) async {
      final r = await _pump(tester, '/library?view=campaigns');
      await tester.tap(_k('campaign-new'));
      await tester.pumpAndSettle();
      await fill(tester, 'Blueberry Cheesecake', 'Shoot batch');
      await tester.tap(_k('campaign-create'));
      await tester.pumpAndSettle();
      final p = _lastParams(r.api, 'campaigns.create');
      expect(p['topic'], 'Blueberry Cheesecake');
      expect(p['kind'], 'Shoot batch');
      expect(p.containsKey('confirm_new'), isFalse);
      expect(currentLocation(r.c), startsWith('/library/campaign/CMP-'));
      expect(
        find.text('Blueberry Cheesecake · Shoot batch · Dec 2026'),
        findsWidgets,
      );
    });

    testWidgets('a match asks "Add to this one instead?"', (tester) async {
      final r = await _pump(tester, '/library?view=campaigns');
      await tester.tap(_k('campaign-new'));
      await tester.pumpAndSettle();
      await fill(tester, 'Carrot Cheesecake', 'Launch');
      await tester.tap(_k('campaign-create'));
      await tester.pumpAndSettle();
      expect(find.text('Add to this one instead?'), findsOneWidget);
      expect(_k('campaign-similar-CMP-00001'), findsOneWidget);
      expect(r.api.calls.where((c) => c == 'campaigns.create').length, 1);
      // Nothing was made: the list has no new card.
      // "Create a new one" sends confirm_new.
      await tester.tap(_k('campaign-create-new-one'));
      await tester.pumpAndSettle();
      final p = _lastParams(r.api, 'campaigns.create');
      expect(p['confirm_new'], true);
      expect(currentLocation(r.c), startsWith('/library/campaign/CMP-0000'));
      expect(currentLocation(r.c), isNot(contains('CMP-00001')));
    });

    testWidgets('"Open this one" goes to the campaign that exists', (
      tester,
    ) async {
      final r = await _pump(tester, '/library?view=campaigns');
      await tester.tap(_k('campaign-new'));
      await tester.pumpAndSettle();
      await fill(tester, 'Carrot Cheesecake', 'Launch');
      await tester.tap(_k('campaign-create'));
      await tester.pumpAndSettle();
      await tester.tap(_k('campaign-similar-open-CMP-00001'));
      await tester.pumpAndSettle();
      expect(
        currentLocation(r.c),
        '/library/campaign/CMP-00001?view=campaigns',
      );
      expect(r.api.callLog.where((e) => e.key == 'campaigns.create').length, 1);
    });

    testWidgets('the lead can start one', (tester) async {
      await _pump(tester, '/library?view=campaigns', role: 'lead');
      expect(_k('campaign-new'), findsOneWidget);
    });
  });

  group('review', () {
    testWidgets('a campaign in the address filters the queue under a chip', (
      tester,
    ) async {
      final r = await _pump(tester, '/review?queue=approve&campaign=CMP-00001');
      expect(_k('campaign-filter-chip'), findsOneWidget);
      expect(
        find.text('Campaign: Carrot Cheesecake · Launch · Dec 2026'),
        findsOneWidget,
      );
      expect(_lastParams(r.api, 'review.queue')['campaign'], 'CMP-00001');
      // The queue holds the campaign's waiting version.
      expect(find.textContaining('PC-00163'), findsWidgets);
    });

    testWidgets('a campaign with nothing waiting shows an empty queue', (
      tester,
    ) async {
      await _pump(tester, '/review?queue=approve&campaign=CMP-00003');
      expect(_k('campaign-filter-chip'), findsOneWidget);
      expect(_k('rq-no-match'), findsWidgets);
    });

    testWidgets('an open item keeps its neighbours inside the campaign', (
      tester,
    ) async {
      final r = await _pump(
        tester,
        '/review?queue=approve&item=PC-00163-v2&campaign=CMP-00001',
      );
      expect(_lastParams(r.api, 'review.item')['campaign'], 'CMP-00001');
      expect(_k('campaign-filter-chip'), findsOneWidget);
    });

    testWidgets('the chip comes off with its cross', (tester) async {
      final r = await _pump(tester, '/review?queue=approve&campaign=CMP-00001');
      await tester.tap(find.byTooltip('Show every piece'));
      await tester.pumpAndSettle();
      expect(_k('campaign-filter-chip'), findsNothing);
      expect(currentLocation(r.c), '/review?queue=approve');
      expect(_lastParams(r.api, 'review.queue').containsKey('campaign'), false);
    });
  });

  group('library and the piece panel', () {
    testWidgets('a row carries its campaign; the chip removes the filter', (
      tester,
    ) async {
      final r = await _pump(tester, '/library');
      expect(_k('library-campaign-PC-00380'), findsOneWidget);
      expect(_k('library-campaign-chip'), findsNothing);
      await goTo(tester, r.c, '/library?campaign=CMP-00001');
      expect(_k('library-campaign-chip'), findsOneWidget);
      expect(_lastParams(r.api, 'pieces.library')['campaign'], 'CMP-00001');
      expect(_k('library-card-PC-00380'), findsOneWidget);
      expect(_k('library-card-PC-00379'), findsNothing);
      await tester.tap(find.byTooltip('Show every piece'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 10));
      expect(currentLocation(r.c), '/library');
      expect(_k('library-card-PC-00379'), findsOneWidget);
    });

    testWidgets('the panel links its campaign and moves the piece', (
      tester,
    ) async {
      final r = await _pump(tester, '/library/piece/PC-00163');
      expect(_k('piece-campaign-row'), findsOneWidget);
      expect(find.text('Carrot Cheesecake · Launch · Dec 2026'), findsWidgets);
      await tester.tap(_k('piece-campaign-move'));
      await tester.pumpAndSettle();
      expect(_k('campaign-pick-dialog'), findsOneWidget);
      await tester.tap(_k('campaign-pick-CMP-00002'));
      await tester.pumpAndSettle();
      final p = _lastParams(r.api, 'pieces.update');
      expect(p['piece_id'], 'PC-00163');
      expect((p['fields'] as Map)['campaign'], 'CMP-00002');
      expect(
        find.descendant(
          of: _k('piece-campaign-row'),
          matching: find.text('Hot chocolate cups · Tease · Dec 2026'),
        ),
        findsOneWidget,
      );
      // The old and the new campaign follow.
      await tester.tap(_k('piece-campaign-link'));
      await tester.pumpAndSettle();
      expect(
        currentLocation(r.c),
        '/library/campaign/CMP-00002?view=campaigns',
      );
    });

    testWidgets('the lead can move a piece too', (tester) async {
      await _pump(tester, '/library/piece/PC-00163', role: 'lead');
      expect(_k('piece-campaign-move'), findsOneWidget);
    });

    testWidgets('a creator sees the campaign but no pencil', (tester) async {
      await _pump(tester, '/library/piece/PC-00163', role: 'creator');
      expect(_k('piece-campaign-link'), findsOneWidget);
      expect(_k('piece-campaign-move'), findsNothing);
    });
  });

  group('the Library section switch on a phone', () {
    for (final size in [const Size(360, 800), const Size(412, 915)]) {
      for (final lang in ['en', 'ar']) {
        for (final view in ['campaigns', 'pieces']) {
          testWidgets('${size.width.toInt()} $lang $view', (tester) async {
            await _pump(
              tester,
              view == 'campaigns' ? '/library?view=campaigns' : '/library',
              width: size.width,
              height: size.height,
              locale: lang,
            );
            expect(tester.takeException(), isNull);
            for (final key in [
              'library-section-pieces',
              'library-section-campaigns',
            ]) {
              final f = _k(key);
              expect(f, findsOneWidget);
              expect(f.hitTestable(), findsOneWidget);
              final r = tester.getRect(f);
              expect(r.left, greaterThanOrEqualTo(0));
              expect(r.right, lessThanOrEqualTo(size.width));
            }
            final seg = tester.getRect(_k('library-section'));
            expect(seg.height, greaterThanOrEqualTo(44));
            expect(seg.right, lessThanOrEqualTo(size.width));
            expect(seg.left, greaterThanOrEqualTo(0));
            if (view == 'campaigns') {
              final n = _k('campaign-new');
              expect(n, findsOneWidget);
              expect(n.hitTestable(), findsOneWidget);
              expect(tester.getRect(n).right, lessThanOrEqualTo(size.width));
            }
          });
        }
      }
    }
  });
}
