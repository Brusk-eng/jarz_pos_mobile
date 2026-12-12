import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/core/config/studio_config.dart';
import 'package:jarz_pos/src/studio/core/frame/studio_frame.dart';
import 'package:jarz_pos/src/studio/core/l10n/studio_locale.dart';
import 'package:jarz_pos/src/studio/core/network/studio_api.dart';
import 'package:jarz_pos/src/studio/core/offline/kv_store.dart';
import 'package:jarz_pos/src/studio/data/fake/fake_studio_api.dart';
import 'package:jarz_pos/src/studio/data/models/studio_enums.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';
import 'package:jarz_pos/src/studio/features/library/library_query.dart';
import 'package:jarz_pos/src/studio/features/library/presentation/library_toolbar.dart';
import 'package:jarz_pos/src/studio/studio_app.dart';

import '../helpers.dart';

Future<ProviderContainer> pumpLibrary(
  WidgetTester tester, {
  double width = 1536,
  double height = 790,
  String locale = 'en',
  String role = 'founder',
  String location = '/library',
  bool frame = true,
}) async {
  usePhone(tester, width: width, height: height);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        studioFakeProvider.overrideWithValue(true),
        studioApiProvider.overrideWithValue(
          FakeStudioApi(role: role, delay: Duration.zero, serverLang: 'en'),
        ),
        studioKvStoreProvider.overrideWithValue(
          MemoryKvStore({'studio.lang.device': locale}),
        ),
        studioFakeRoleProvider.overrideWithValue(role),
        studioLocaleProvider.overrideWith((ref) => Locale(locale)),
        studioFrameOverrideProvider.overrideWithValue(frame),
      ],
      child: const StudioApp(),
    ),
  );
  await tester.pumpAndSettle();
  final c = ProviderScope.containerOf(tester.element(find.byType(StudioApp)));
  await goTo(tester, c, location);
  return c;
}

Finder _k(String key) => find.byKey(ValueKey(key));

LibraryRow _row(
  String id, {
  PieceStage stage = PieceStage.approved,
  UseLane lane = UseLane.paid,
  PieceUse use = PieceUse.paidOnly,
  bool posted = false,
  bool scheduled = false,
  bool inAds = false,
  bool ranBefore = false,
  bool ready = false,
  bool notUsed = false,
  String? rejected,
  VerdictLabel? verdict,
  AdDecision? decision,
}) => LibraryRow(
  piece: PieceSummary(
    id: id,
    title: id,
    format: PieceFormat.reel,
    stage: stage,
    flavours: const [],
    noFlavour: false,
    modified: '2026-12-01T10:00:00+02:00',
    actions: const [],
    use: use,
    useLane: lane,
    rejected: rejected,
    adDecision: decision == null ? null : AdDecisionInfo(decision: decision),
    verdict: verdict == null
        ? null
        : VerdictBrief(
            label: verdict,
            phase: VerdictPhase.finalValue,
            stale: false,
          ),
  ),
  usageFlags: UsageFlags(
    posted: posted,
    scheduled: scheduled,
    inAds: inAds,
    ranBefore: ranBefore,
    ready: ready,
    notUsed: notUsed,
  ),
);

void main() {
  group('the address carries every filter', () {
    test('a query survives a round trip through its address', () {
      const q = LibraryQuery(
        view: LibraryView.ads,
        flag: LibraryFlag.ranBefore,
        use: PieceUse.feedPaid,
        format: PieceFormat.reel,
        flavourId: 'red-velvet-cheesecake',
        lang: LibraryLang.both,
        q: 'PC-0038 spoon',
      );
      final back = LibraryQuery.fromUri(Uri.parse(q.toLocation()));
      expect(back, q);
      expect(
        LibraryQuery.fromUri(Uri.parse(back.toLocation(pieceId: 'PC-00380'))),
        q,
      );
    });

    test('the For ads link is the short stable one', () {
      expect(
        const LibraryQuery(view: LibraryView.ads).toLocation(),
        '/library?view=ads',
      );
      expect(const LibraryQuery().toLocation(), '/library');
      expect(
        const LibraryQuery(flag: LibraryFlag.ready).toLocation(),
        '/library?f=ready',
      );
    });

    test('a bare address is For ads for the lead only', () {
      expect(LibraryQuery.fromParams(const {}).view, LibraryView.all);
      expect(
        LibraryQuery.fromParams(const {}, defaultAds: true).view,
        LibraryView.ads,
      );
      // The lead can still pick the full list, and the link keeps saying so.
      final all = LibraryQuery.fromParams(const {
        'view': 'all',
      }, defaultAds: true);
      expect(all.view, LibraryView.all);
      expect(all.toLocation(), '/library?view=all');
    });

    test('a link with rubbish in it reads as the plain list', () {
      final q = LibraryQuery.fromParams(const {
        'f': 'nope',
        'use': 'nope',
        'format': 'nope',
        'lang': 'xx',
      });
      expect(q, const LibraryQuery());
    });

    test('the share link puts the route after the hash', () {
      expect(
        libraryShareUrl(
          '/library?view=ads',
          base: Uri.parse('https://studio.example.test/app/?rc=1#/today'),
        ),
        'https://studio.example.test/app/#/library?view=ads',
      );
      expect(libraryShareUrl('/library?view=ads'), '/library?view=ads');
    });
  });

  group('For ads grouping', () {
    test('four groups in order, never rejected, only paid use', () {
      final groups = groupForAds([
        _row('in-ads', stage: PieceStage.posted, posted: true, inAds: true),
        _row('ran', stage: PieceStage.posted, posted: true, ranBefore: true),
        _row('posted', stage: PieceStage.posted, posted: true),
        _row('ready', ready: true),
        _row('unused', ready: true, notUsed: true),
        _row('rej', rejected: 'no', ready: true),
        _row(
          'organic',
          lane: UseLane.organic,
          use: PieceUse.feedOnly,
          ready: true,
        ),
        _row('review', stage: PieceStage.inReview),
        _row('both', lane: UseLane.both, use: PieceUse.feedPaid, ready: true),
      ]);
      expect(groups.map((g) => g.key), [
        AdsGroupKey.readyNeverUsed,
        AdsGroupKey.postedNeverRan,
        AdsGroupKey.ranBefore,
        AdsGroupKey.inAdsNow,
      ]);
      List<String> ids(int i) => [for (final r in groups[i].rows) r.piece.id];
      // Not used comes before plain Ready.
      expect(ids(0), ['unused', 'ready', 'both']);
      expect(ids(1), ['posted']);
      expect(ids(2), ['ran']);
      expect(ids(3), ['in-ads']);
    });

    test('Read counts, and every piece is in exactly one group', () {
      final rows = [
        _row('in-ads', stage: PieceStage.posted, posted: true, inAds: true),
        _row('ran', stage: PieceStage.read, posted: true, ranBefore: true),
        _row('read-run', stage: PieceStage.read, posted: true, ready: true),
        _row('read-none', stage: PieceStage.read, posted: true),
        _row('posted-run', stage: PieceStage.posted, posted: true, ready: true),
        _row('sched', stage: PieceStage.scheduled, scheduled: true),
        _row('unstamped', ready: true),
        _row('fix', verdict: VerdictLabel.fIX),
        _row('drop', stage: PieceStage.posted, posted: true, verdict: VerdictLabel.dROP),
        _row('blocked', verdict: VerdictLabel.bLOCKED),
        _row('rej', rejected: 'no', ready: true),
        _row('review', stage: PieceStage.inReview),
        _row('feed-only', lane: UseLane.organic, use: PieceUse.feedOnly),
      ];
      final groups = groupForAds(rows);
      List<String> ids(AdsGroupKey k) => [
        for (final g in groups.where((g) => g.key == k))
          for (final r in g.rows) r.piece.id,
      ];
      expect(ids(AdsGroupKey.inAdsNow), ['in-ads']);
      expect(ids(AdsGroupKey.ranBefore), ['ran']);
      expect(ids(AdsGroupKey.postedNeverRan), [
        'read-run',
        'read-none',
        'posted-run',
        'sched',
      ]);
      expect(ids(AdsGroupKey.readyNeverUsed), ['unstamped']);
      expect(ids(AdsGroupKey.needsFix), ['fix', 'drop', 'blocked']);
      final all = [for (final g in groups) ...g.rows.map((r) => r.piece.id)];
      expect(all.length, rows.where(canGoToAds).length);
      expect(all.toSet().length, all.length);
    });

    test('a refused piece is not for ads', () {
      expect(canGoToAds(_row('r', ready: true, decision: AdDecision.refused)), isFalse);
    });

    test('empty groups are left out', () {
      expect(groupForAds([_row('a', ready: true)]).length, 1);
      expect(groupForAds(const []), isEmpty);
    });

    test('an older server with no lane reads the lane from the use', () {
      final r = LibraryRow(
        piece: _row(
          'x',
          ready: true,
        ).piece.copyWith(useLane: null, use: PieceUse.trialPaid),
        usageFlags: _row('x', ready: true).usageFlags,
      );
      expect(canGoToAds(r), isTrue);
    });
  });

  group('Library, wide (1536x790)', () {
    testWidgets('chips with counts, cards with flags and sell score', (
      tester,
    ) async {
      await pumpLibrary(tester);
      expect(find.text('All 214'), findsOneWidget);
      expect(find.text('Posted 41'), findsOneWidget);
      expect(find.text('Scheduled 9'), findsOneWidget);
      expect(find.text('In ads 22'), findsOneWidget);
      expect(find.text('Ran before 17'), findsOneWidget);
      expect(find.text('Ready 14'), findsOneWidget);
      expect(find.text('Not used 6'), findsOneWidget);
      // Default is All, with a Use chip on each card.
      expect(_k('library-card-PC-00380'), findsOneWidget);
      expect(find.text('PC-00380  Speculoos spoon'), findsOneWidget);
      expect(_k('library-flag-PC-00380-posted'), findsOneWidget);
      expect(find.text('Posted 3 Dec'), findsOneWidget);
      expect(_k('library-flag-PC-00380-in_ads'), findsOneWidget);
      expect(find.text('In ads now'), findsOneWidget);
      expect(find.text('Ready since 9 Dec'), findsOneWidget);
      expect(_k('library-sell-PC-00380'), findsOneWidget);
      expect(find.text('RUN · Sell 4.2'), findsWidgets);
      expect(find.byKey(const ValueKey('use-chip')), findsWidgets);
      // No Organic / Paid switch.
      expect(_k('studio-mode-switch'), findsNothing);
    });

    testWidgets('a chip puts its flag in the address', (tester) async {
      final c = await pumpLibrary(tester);
      await tester.tap(_k('library-chip-ready'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/library?f=ready');
      await tester.tap(_k('library-chip-all'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/library');
    });

    testWidgets('a card opens the panel beside the list', (tester) async {
      final c = await pumpLibrary(tester);
      await tester.tap(_k('library-open-PC-00380'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/library/piece/PC-00380');
      expect(_k('tab-workspace-panel'), findsOneWidget);
      // The list is still there next to it.
      expect(_k('library-card-PC-00379'), findsOneWidget);
    });

    testWidgets('filters stay in the address when a piece opens', (
      tester,
    ) async {
      final c = await pumpLibrary(tester, location: '/library?f=ready');
      await tester.tap(_k('library-open-PC-00380'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/library/piece/PC-00380?f=ready');
    });

    testWidgets('search puts its text in the address', (tester) async {
      final c = await pumpLibrary(tester);
      await tester.enterText(_k('library-search'), 'PC-00380');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/library?q=PC-00380');
    });

    testWidgets('a pasted link restores the chip and the filters', (
      tester,
    ) async {
      await pumpLibrary(
        tester,
        location: '/library?f=posted&format=reel&q=spoon',
      );
      final chip = tester.widget<ChoiceChip>(
        find.descendant(
          of: _k('library-chip-posted'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(chip.selected, isTrue);
      expect(
        tester.widget<TextField>(_k('library-search')).controller!.text,
        'spoon',
      );
      expect(_k('library-clear'), findsOneWidget);
    });

    testWidgets('Stories sit behind a chip, off by default for the founder', (
      tester,
    ) async {
      await pumpLibrary(tester);
      final chip = tester.widget<ChoiceChip>(
        find.descendant(
          of: _k('library-stories'),
          matching: find.byType(ChoiceChip),
        ),
      );
      expect(chip.selected, isFalse);
    });

    testWidgets('Copy link copies the address of this list', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pumpLibrary(tester, height: 3000, location: '/library?view=ads');
      await tester.tap(_k('library-copy-link'));
      await tester.pumpAndSettle();
      expect(copied, '/library?view=ads');
    });
  });

  group('For ads', () {
    testWidgets('groups, in ads last and marked', (tester) async {
      await pumpLibrary(tester, height: 3000, location: '/library?view=ads');
      expect(_k('library-group-readyNeverUsed'), findsOneWidget);
      expect(_k('library-group-inAdsNow'), findsOneWidget);
      // The organic and in-review pieces of the fixture are not here.
      expect(_k('library-card-PC-00371'), findsNothing);
      expect(_k('library-card-PC-00163'), findsNothing);
      expect(_k('library-card-PC-00379'), findsOneWidget);
      expect(_k('library-card-PC-00380'), findsOneWidget);
      final ready = tester.getTopLeft(_k('library-group-readyNeverUsed')).dy;
      final now = tester.getTopLeft(_k('library-group-inAdsNow')).dy;
      expect(ready, lessThan(now));
      // The chip row is for the full list only.
      expect(_k('library-chips'), findsNothing);
    });

    testWidgets('the lead lands on For ads, and can switch to all', (
      tester,
    ) async {
      final c = await pumpLibrary(tester, role: 'lead', height: 3000);
      expect(_k('library-group-inAdsNow'), findsOneWidget);
      await tester.tap(_k('library-view-all'));
      await tester.pumpAndSettle();
      expect(currentLocation(c), '/library?view=all');
      expect(_k('library-chips'), findsOneWidget);
    });

    testWidgets('the founder lands on the full list', (tester) async {
      await pumpLibrary(tester);
      expect(_k('library-chips'), findsOneWidget);
      expect(_k('library-group-inAdsNow'), findsNothing);
    });
  });

  group('Library, phone (390)', () {
    testWidgets('chips scroll sideways; a card opens the piece full page', (
      tester,
    ) async {
      await pumpLibrary(tester, width: 390, height: 844);
      expect(_k('library-chips'), findsOneWidget);
      await tester.tap(_k('library-open-PC-00380'));
      await tester.pumpAndSettle();
      expect(_k('panel-bar'), findsOneWidget);
      expect(_k('tab-workspace-panel'), findsNothing);
      expect(_k('library-open-PC-00379'), findsNothing);
    });

    testWidgets('Arabic labels', (tester) async {
      await pumpLibrary(tester, width: 390, height: 844, locale: 'ar');
      expect(find.text('اتنشر 41'), findsOneWidget);
      expect(find.text('جاهز 14'), findsOneWidget);
      expect(find.text('في الإعلانات دلوقتي 22'), findsOneWidget);
      expect(find.text('اتعمل إعلان قبل كده 17'), findsOneWidget);
      expect(find.text('متستخدمش 6'), findsOneWidget);
      expect(find.text('متجدول 9'), findsOneWidget);
    });
  });

  group('frame off stays as it was', () {
    testWidgets('the old Library keeps its Organic / Paid switch', (
      tester,
    ) async {
      await pumpLibrary(tester, frame: false, location: '/library');
      expect(_k('studio-mode-switch'), findsOneWidget);
      expect(_k('library-chips'), findsNothing);
    });
  });

  group('Card grid', () {
    int mostCardsInARow(WidgetTester tester) {
      final tops = find
          .byWidgetPredicate(
            (w) =>
                w.key is ValueKey &&
                (w.key! as ValueKey).value.toString().startsWith(
                  'library-card-',
                ),
          )
          .evaluate()
          .map(
            (e) => (e.renderObject! as RenderBox).localToGlobal(Offset.zero).dy,
          )
          .toList();
      return tops
          .map((t) => tops.where((y) => y == t).length)
          .reduce((a, b) => a > b ? a : b);
    }

    testWidgets('1536 wide: at least 4 columns', (tester) async {
      await pumpLibrary(tester);
      expect(mostCardsInARow(tester), greaterThanOrEqualTo(4));
    });

    testWidgets('1536 wide with the panel open: at least 3 columns', (
      tester,
    ) async {
      await pumpLibrary(tester, location: '/library/piece/PC-00380');
      expect(_k('tab-workspace-panel'), findsOneWidget);
      expect(mostCardsInARow(tester), greaterThanOrEqualTo(3));
    });

    testWidgets('1024 wide with the panel open: one column', (tester) async {
      await pumpLibrary(
        tester,
        width: 1024,
        height: 768,
        location: '/library/piece/PC-00380',
      );
      expect(mostCardsInARow(tester), 1);
    });

    testWidgets('1024 wide: several columns', (tester) async {
      await pumpLibrary(tester, width: 1024, height: 768);
      expect(mostCardsInARow(tester), greaterThanOrEqualTo(2));
    });

    testWidgets('390 wide: one column', (tester) async {
      await pumpLibrary(tester, width: 390, height: 844);
      expect(mostCardsInARow(tester), 1);
    });

    testWidgets('For ads keeps its group headers over a grid', (tester) async {
      await pumpLibrary(tester, height: 3000, location: '/library?view=ads');
      expect(_k('library-group-readyNeverUsed'), findsOneWidget);
      expect(_k('library-group-inAdsNow'), findsOneWidget);
    });
  });
}
