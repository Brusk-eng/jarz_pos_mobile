import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/studio_async_view.dart';
import '../../shell/more_common.dart';
import '../../shell/more_strings.dart';
import '../data/pieces_repository.dart';
import '../pieces_strings.dart';
import 'piece_widgets.dart';

/// Paid mode of the Pieces tab: the creatives for ads, in four groups in this
/// order, each with its count (`pieces.paid_view`):
///
/// 1. Ready for ads (Approved or later, verdict RUN, not in ads),
/// 2. In ads now (the last 7 days: spend, purchases, cost per purchase),
/// 3. Ran before (totals since 1 Nov and the outcome: scaled or stopped),
/// 4. Needs a fix for ads (verdict FIX).
///
/// It replaces the body of Board, This week, List and Ready. Each item is the
/// ordinary piece card (its picture, title and tap to open). Reels, trial
/// reels, statics and carousels only: the server leaves stories and tasks out.
class PiecesPaidView extends ConsumerWidget {
  const PiecesPaidView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = PiecesStrings.of(context);
    final view = ref.watch(paidViewProvider);
    return StudioAsyncView<PaidView>(
      value: view,
      onRetry: () => ref.invalidate(paidViewProvider),
      isEmpty: (v) =>
          v.ready.count +
              v.inAds.count +
              v.ranBefore.count +
              v.needsFix.count ==
          0,
      empty: StudioEmptyConfig(
        purpose: s.paidEmptyAll,
        firstStep: s.paidEmptyAll,
        icon: Icons.campaign_outlined,
      ),
      builder: (context, v) => RefreshIndicator(
        onRefresh: () async => ref.refresh(paidViewProvider.future),
        child: ListView(
          key: const ValueKey('paid-view'),
          padding: const EdgeInsets.all(StudioSpacing.gutter),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const ValueKey('paid-view-open-results'),
                onPressed: () => context.go('/more/paid'),
                icon: const Icon(Icons.bar_chart, size: 18),
                label: Text(s.paidOpenResults),
              ),
            ),
            _Group(
              keyName: 'ready',
              title: s.paidReady,
              group: v.ready,
              extra: (i) => _verdictPill(context, i),
            ),
            _Group(
              keyName: 'in-ads',
              title: s.paidInAds,
              group: v.inAds,
              extra: (i) => _figures(context, i, week: true),
            ),
            _Group(
              keyName: 'ran-before',
              title: s.paidRanBefore,
              group: v.ranBefore,
              extra: (i) => _figures(context, i, week: false),
            ),
            _Group(
              keyName: 'needs-fix',
              title: s.paidNeedsFix,
              group: v.needsFix,
              extra: (i) => _verdictPill(context, i),
            ),
            const SizedBox(height: StudioSpacing.xxl),
          ],
        ),
      ),
    );
  }
}

/// The figures line of an item: 7 days for "In ads now", since 1 Nov for
/// "Ran before" with the outcome chip.
Widget? _figures(BuildContext context, PaidViewItem i, {required bool week}) {
  final f = i.figures;
  final s = PiecesStrings.of(context);
  final m = MoreStrings.of(context);
  final outcome = week ? null : i.outcome;
  if (f == null && outcome == null) return null;
  final cpa = f?.cpa == null ? null : m.egp(f!.cpa!);
  final line = f == null
      ? null
      : week
      ? s.paidWeekFigures(m.egp(f.spend), f.purchases, cpa)
      : s.paidTotalFigures(m.egp(f.spend), f.purchases, cpa);
  return Wrap(
    spacing: StudioSpacing.sm,
    runSpacing: StudioSpacing.xs,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      if (outcome != null && s.paidOutcome(outcome).isNotEmpty)
        MorePill(
          key: ValueKey('paid-view-outcome-${i.piece.id}'),
          s.paidOutcome(outcome),
          foreground: outcome == 'scaled'
              ? Colors.white
              : StudioColors.plumMuted,
          background: outcome == 'scaled'
              ? StudioColors.success
              : const Color(0xFFF2EFF3),
        ),
      if (line != null)
        Text(
          line,
          key: ValueKey('paid-view-figures-${i.piece.id}'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
    ],
  );
}

/// The sell verdict (RUN, FIX) of an item that carries one.
Widget? _verdictPill(BuildContext context, PaidViewItem i) {
  final code = switch (i.verdict) {
    VerdictLabel.rUN => 'RUN',
    VerdictLabel.fIX => 'FIX',
    VerdictLabel.dROP => 'DROP',
    _ => null,
  };
  if (code == null) return null;
  return Align(
    alignment: AlignmentDirectional.centerStart,
    child: MorePill(
      key: ValueKey('paid-view-verdict-${i.piece.id}'),
      code,
      foreground: code == 'RUN' ? Colors.white : const Color(0xFF7A5A12),
      background: code == 'RUN'
          ? StudioColors.success
          : const Color(0xFFF5E8CC),
    ),
  );
}

class _Group extends StatelessWidget {
  const _Group({
    required this.keyName,
    required this.title,
    required this.group,
    required this.extra,
  });

  final String keyName;
  final String title;
  final PaidViewGroup group;
  final Widget? Function(PaidViewItem) extra;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Column(
      key: ValueKey('paid-group-$keyName'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: StudioSpacing.md,
            bottom: StudioSpacing.sm,
          ),
          child: Text(
            '$title · ${group.count}',
            key: ValueKey('paid-group-$keyName-h'),
            style: textTheme.titleMedium,
          ),
        ),
        if (group.items.isEmpty)
          Text(s.paidGroupEmpty, style: textTheme.bodySmall),
        for (final i in group.items) PieceCard(piece: i.piece, extra: extra(i)),
        if (group.count > group.items.length)
          Padding(
            padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
            child: Text(
              s.paidMore(group.items.length, group.count),
              style: textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}
