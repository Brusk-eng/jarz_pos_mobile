import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../campaigns_data.dart';
import '../campaigns_strings.dart';

/// The two-way switch in the Library header: Pieces | Campaigns. Pieces goes
/// to `/library`, Campaigns to `/library?view=campaigns`.
class LibrarySectionSwitch extends StatelessWidget {
  const LibrarySectionSwitch({super.key, required this.campaigns});

  final bool campaigns;

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    return SegmentedButton<bool>(
      key: const ValueKey('library-section'),
      showSelectedIcon: false,
      style: const ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(0, 44)),
      ),
      segments: [
        ButtonSegment(
          value: false,
          label: Text(
            t.sectionPieces,
            key: const ValueKey('library-section-pieces'),
          ),
        ),
        ButtonSegment(
          value: true,
          label: Text(
            t.sectionCampaigns,
            key: const ValueKey('library-section-campaigns'),
          ),
        ),
      ],
      selected: {campaigns},
      onSelectionChanged: (v) =>
          context.go(v.first ? '/library?view=campaigns' : '/library'),
    );
  }
}

/// A small read-only pill. [gold] is the "On hold: no date" look.
class CampaignPill extends StatelessWidget {
  const CampaignPill({
    super.key,
    required this.label,
    this.gold = false,
    this.strong = false,
  });

  final String label;
  final bool gold;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    if (gold) {
      bg = StudioColors.jarzGold.withValues(alpha: 0.22);
      fg = StudioColors.deepPlum;
    } else if (strong) {
      bg = StudioColors.berryPink;
      fg = Colors.white;
    } else {
      bg = StudioColors.softBlush;
      fg = StudioColors.deepPlum;
    }
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.sm,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(StudioRadii.pill),
        border: gold ? Border.all(color: StudioColors.jarzGold) : null,
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: StudioTextStyles.caption.copyWith(color: fg),
      ),
    );
  }
}

/// The status pill and, when the campaign has no date, the gold one.
class CampaignPills extends StatelessWidget {
  const CampaignPills({
    super.key,
    required this.id,
    required this.status,
    required this.noDate,
  });

  final String id;
  final StudioCampaignStatus? status;
  final bool noDate;

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    return Wrap(
      spacing: StudioSpacing.xs,
      runSpacing: StudioSpacing.xs,
      children: [
        if (status != null && status != StudioCampaignStatus.unknown)
          CampaignPill(
            key: ValueKey('campaign-status-$id'),
            label: t.status(status!.wire),
          ),
        if (noDate)
          CampaignPill(
            key: ValueKey('campaign-nodate-$id'),
            label: t.onHoldNoDate,
            gold: true,
          ),
      ],
    );
  }
}

/// The status line of a piece and its colour.
(String, Color) campaignPieceStateLine(CampaignsStrings t, CampaignPiece p) =>
    switch (campaignPieceState(p)) {
      CampaignPieceState.waiting => (t.pieceWaiting, StudioColors.warning),
      CampaignPieceState.sentBack => (t.pieceSentBack, StudioColors.danger),
      CampaignPieceState.inAds => (t.pieceInAds, StudioColors.success),
      CampaignPieceState.posted => (t.piecePosted, StudioColors.success),
      CampaignPieceState.approved => (t.pieceApproved, StudioColors.success),
      CampaignPieceState.parked => (t.pieceParked, StudioColors.plumMuted),
      CampaignPieceState.inProgress => (
        t.pieceInProgress,
        StudioColors.plumMuted,
      ),
    };

/// One campaign in the list: cover, title, kind, pieces, round, a progress
/// bar (approved of pieces), the status pill and how many wait for you.
class CampaignCard extends StatelessWidget {
  const CampaignCard({
    super.key,
    required this.row,
    required this.selected,
    required this.onOpen,
  });

  final CampaignRow row;
  final bool selected;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    final textTheme = Theme.of(context).textTheme;
    final tot = row.totals;
    final value = tot.pieces == 0 ? 0.0 : tot.approved / tot.pieces;
    return DecoratedBox(
      key: ValueKey('campaign-card-${row.id}'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(StudioRadii.md),
        border: selected
            ? Border.all(color: StudioColors.berryPink, width: 2)
            : null,
      ),
      child: Card(
        margin: const EdgeInsets.only(bottom: StudioSpacing.sm),
        child: InkWell(
          key: ValueKey('campaign-open-${row.id}'),
          borderRadius: BorderRadius.circular(StudioRadii.md),
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(StudioSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StudioThumb(
                  media: row.coverThumb,
                  width: 56,
                  height: 70,
                  radius: BorderRadius.circular(StudioRadii.sm),
                ),
                const SizedBox(width: StudioSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.title,
                        key: ValueKey('campaign-title-${row.id}'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleSmall,
                      ),
                      const SizedBox(height: StudioSpacing.xs),
                      Text(
                        [
                          t.kind(row.kind.wire),
                          t.piecesCount(tot.pieces),
                          t.roundN(row.currentRound),
                        ].join(' · '),
                        key: ValueKey('campaign-meta-${row.id}'),
                        style: StudioTextStyles.caption,
                      ),
                      const SizedBox(height: StudioSpacing.sm),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(StudioRadii.pill),
                        child: LinearProgressIndicator(
                          key: ValueKey('campaign-progress-${row.id}'),
                          value: value,
                          minHeight: 6,
                          backgroundColor: StudioColors.border,
                          color: StudioColors.berryPink,
                        ),
                      ),
                      const SizedBox(height: StudioSpacing.xs),
                      Text(
                        t.approvedOf(tot.approved, tot.pieces),
                        style: StudioTextStyles.caption,
                      ),
                      const SizedBox(height: StudioSpacing.xs),
                      CampaignPills(
                        id: row.id,
                        status: row.status,
                        noDate: row.noDate,
                      ),
                      if (tot.waiting > 0)
                        Padding(
                          padding: const EdgeInsets.only(top: StudioSpacing.xs),
                          child: Text(
                            t.waitingForYou(tot.waiting),
                            key: ValueKey('campaign-waiting-${row.id}'),
                            style: textTheme.bodySmall?.copyWith(
                              color: StudioColors.warning,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Campaign: <title>" with a cross: shown above a list that one campaign
/// filters (the Review queue, the Library pieces).
class CampaignFilterChip extends ConsumerWidget {
  const CampaignFilterChip({
    super.key,
    required this.campaignId,
    required this.onRemove,
    this.onOpen,
  });

  final String campaignId;
  final VoidCallback onRemove;

  /// Tapping the label (opens the campaign); null leaves the chip static.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = CampaignsStrings.of(context);
    final title =
        ref.watch(campaignProvider(campaignId)).valueOrNull?.title ??
        campaignId;
    return InputChip(
      key: const ValueKey('campaign-filter-chip'),
      label: Text(t.campaignChip(title)),
      backgroundColor: StudioColors.softBlush,
      deleteButtonTooltipMessage: t.removeFilter,
      onPressed: onOpen,
      onDeleted: onRemove,
    );
  }
}
