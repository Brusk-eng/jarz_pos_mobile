import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/layout/studio_layout.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/studio_tr.dart';
import '../../../shared/view_edit_scaffold.dart';
import '../../shell/more_common.dart';
import '../../shell/more_strings.dart';
import '../paid_strings.dart';
import '../state/paid_results_state.dart';
import 'paid_common.dart';

/// What the founder sees in More > Paid: the rounds that ran and each ad in
/// them, with its spend, purchases, cost per purchase, how it ended (winner,
/// retired, running) and which piece it is. Results only: nothing here adds
/// to the queue, edits a round, steps a budget or clears a state; those are
/// the marketing lead's.
class PaidResultsScreen extends ConsumerWidget {
  const PaidResultsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = PaidStrings.of(context);
    final value = ref.watch(paidResultsProvider);
    return ViewEditScaffold(
      contentWidth: StudioContentWidth.full,
      title: t.title,
      parentRoute: '/more',
      actions: [
        moreHelpAction(
          context,
          title: t.title,
          lines: [
            context.tr(
              'What ran in paid and what it did, round by round, to steer the creative. Results only: the marketing lead runs the rounds, the queue and the budget steps.',
              'اللي اشتغل في الـ paid واللي حصل، جولة بجولة، عشان توجّه الكريتيف. نتايج بس: مسؤول التسويق هو اللي بيشغّل الجولات والطابور وخطوات الميزانية.',
            ),
          ],
        ),
      ],
      body: MoreBody(
        maxWidth: StudioContentWidth.full,
        child: StudioAsyncView<List<PaidRound>>(
          emptyOnNotFound: true,
          value: value,
          onRetry: () => ref.invalidate(paidResultsProvider),
          empty: StudioEmptyConfig(
            purpose: context.tr(
              'No paid round has run yet.',
              'لسه مفيش جولة paid اشتغلت.',
            ),
            firstStep: context.tr(
              'When the marketing lead launches a round, its ads and results show here.',
              'أول ما مسؤول التسويق يطلّق جولة، الإعلانات ونتايجها هتظهر هنا.',
            ),
            icon: Icons.campaign_outlined,
          ),
          isEmpty: (rounds) => rounds.isEmpty,
          builder: (context, rounds) => RefreshIndicator(
            onRefresh: () async => ref.refresh(paidResultsProvider.future),
            child: ListView(
              key: const ValueKey('paid-results'),
              padding: const EdgeInsets.only(bottom: StudioSpacing.xxl),
              children: [for (final r in rounds) _RoundResults(round: r)],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundResults extends StatelessWidget {
  const _RoundResults({required this.round});

  final PaidRound round;

  @override
  Widget build(BuildContext context) {
    final m = MoreStrings.of(context);
    final totals = PaidTotals.of([round]);
    final head = [
      round.title ?? round.code,
      m.date(round.launchDate),
    ].join(' · ');
    return Column(
      key: ValueKey('paid-round-${round.code}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel(head),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: StudioSpacing.gutter),
          child: Text(
            _totalsLine(context, totals),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (round.ads.isEmpty)
          Padding(
            padding: const EdgeInsets.all(StudioSpacing.gutter),
            child: Text(
              context.tr('No ads in this round.', 'مفيش إعلانات في الجولة دي.'),
            ),
          )
        else
          for (final ad in round.ads) _AdResult(ad: ad),
      ],
    );
  }
}

String _totalsLine(BuildContext context, PaidTotals t) {
  final m = MoreStrings.of(context);
  if (t.ads == 0) {
    return context.tr('No numbers yet.', 'لسه مفيش أرقام.');
  }
  return [
    context.tr('${t.ads} ads', '${t.ads} إعلان'),
    m.egp(t.spend),
    context.tr('${t.purchases} purchases', '${t.purchases} مشتريات'),
    if (t.cpa != null)
      context.tr('${m.egp(t.cpa!)} each', '${m.egp(t.cpa!)} للشراء'),
  ].join(' · ');
}

String outcomeLabel(BuildContext context, PaidOutcome o) => switch (o) {
  PaidOutcome.winner => context.tr('Winner', 'كاسب'),
  PaidOutcome.retired => context.tr('Retired', 'متوقف'),
  PaidOutcome.running => context.tr('Running', 'شغّال'),
};

class _AdResult extends StatelessWidget {
  const _AdResult({required this.ad});

  final PaidAd ad;

  @override
  Widget build(BuildContext context) {
    final t = PaidStrings.of(context);
    final m = MoreStrings.of(context);
    final theme = Theme.of(context);
    final n = ad.numbers;
    final colors = adStateColors(ad.state);
    final piece = ad.piece;
    return MoreCard(
      onTap: piece == null ? null : () => context.push('/pieces/${piece.id}'),
      padding: const EdgeInsets.all(StudioSpacing.md),
      child: Row(
        key: ValueKey('paid-ad-${ad.id}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 56, height: 56, child: StudioThumb(media: ad.thumb)),
          const SizedBox(width: StudioSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  piece?.title ?? ad.name,
                  style: theme.textTheme.titleSmall,
                ),
                if (piece != null)
                  Text(ad.name, style: theme.textTheme.bodySmall),
                const SizedBox(height: StudioSpacing.xs),
                Wrap(
                  spacing: StudioSpacing.sm,
                  runSpacing: StudioSpacing.xs,
                  children: [
                    MorePill(
                      key: ValueKey('paid-outcome-${ad.id}'),
                      outcomeLabel(context, outcomeOf(ad)),
                      foreground: colors.fg,
                      background: colors.bg,
                    ),
                    MorePill(t.stateLabel(ad.state)),
                  ],
                ),
                const SizedBox(height: StudioSpacing.sm),
                if (n == null)
                  Text(t.noNumbersYet, style: theme.textTheme.bodySmall)
                else
                  Row(
                    children: [
                      _Num(t.spend, m.egp(n.spend)),
                      _Num(t.purchases, '${n.purchases}'),
                      _Num(
                        t.costPerPurchase,
                        n.cpa == null ? t.noPurchasesYet : m.egp(n.cpa!),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Num extends StatelessWidget {
  const _Num(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          Text(value, style: theme.textTheme.titleSmall),
        ],
      ),
    );
  }
}

/// The founder's one-line card on Today: "Paid this week: 6 ads ran · 4,200
/// EGP · 14 purchases · 300 EGP each". Folded to that one line; a tap opens
/// a few lines more and a link to More > Paid. It says nothing while the
/// numbers load, when the server cannot answer, or when no round has run.
class PaidWeekCard extends ConsumerStatefulWidget {
  const PaidWeekCard({super.key});

  @override
  ConsumerState<PaidWeekCard> createState() => _PaidWeekCardState();
}

class _PaidWeekCardState extends ConsumerState<PaidWeekCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final week = ref.watch(paidWeekProvider).valueOrNull;
    if (week == null) return const SizedBox.shrink();
    final m = MoreStrings.of(context);
    final theme = Theme.of(context);
    final totals = week.totals;
    final lead = week.thisWeek
        ? context.tr('Paid this week', 'الـ paid الأسبوع ده')
        : context.tr(
            'Paid, last round (${week.rounds.first.code})',
            'الـ paid، آخر جولة (${week.rounds.first.code})',
          );
    final line = totals.ads == 0
        ? context.tr('$lead: no numbers yet', '$lead: لسه مفيش أرقام')
        : [
            context.tr(
              '$lead: ${totals.ads} ads ran',
              '$lead: ${totals.ads} إعلان اشتغل',
            ),
            m.egp(totals.spend),
            context.tr(
              '${totals.purchases} purchases',
              '${totals.purchases} مشتريات',
            ),
            if (totals.cpa != null)
              context.tr(
                '${m.egp(totals.cpa!)} each',
                '${m.egp(totals.cpa!)} للشراء',
              ),
          ].join(' · ');
    final ads = [
      for (final r in week.rounds)
        for (final a in r.ads)
          if (a.numbers != null) a,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.gutter,
        vertical: StudioSpacing.xs,
      ),
      child: Card(
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              key: const ValueKey('paid-week-card'),
              leading: const Icon(Icons.campaign_outlined),
              title: Text(line),
              trailing: Icon(_open ? Icons.expand_less : Icons.expand_more),
              onTap: () => setState(() => _open = !_open),
            ),
            if (_open) ...[
              for (final a in ads.take(5))
                ListTile(
                  key: ValueKey('paid-week-ad-${a.id}'),
                  dense: true,
                  title: Text(a.piece?.title ?? a.name),
                  subtitle: Text(
                    [
                      outcomeLabel(context, outcomeOf(a)),
                      m.egp(a.numbers!.spend),
                      context.tr(
                        '${a.numbers!.purchases} purchases',
                        '${a.numbers!.purchases} مشتريات',
                      ),
                    ].join(' · '),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  key: const ValueKey('paid-week-open'),
                  onPressed: () => context.go('/more/paid'),
                  child: Text(
                    context.tr('Open Paid results', 'افتح نتايج الـ Paid'),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
