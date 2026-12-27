import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/studio_chips.dart';
import '../../../shared/studio_error_text.dart';
import '../../../shared/studio_toast.dart';
import '../../library/library_query.dart';
import '../../pieces/presentation/piece_panel_parts.dart' show PanelBar;
import '../../session/state/studio_session_notifier.dart';
import '../../../core/roles/studio_role.dart';
import '../campaigns_data.dart';
import '../campaigns_strings.dart';
import 'campaign_forms.dart';
import 'campaign_quick_look.dart';
import 'campaign_widgets.dart';

/// The campaign page (`/library/campaign/:id`): facts, the step strip, round
/// chips, the pieces grouped by idea, and the buttons that act on the whole
/// campaign.
class CampaignDetail extends ConsumerStatefulWidget {
  const CampaignDetail({
    super.key,
    required this.campaignId,
    required this.listPath,
  });

  final String campaignId;

  /// Where Close (wide) and Back (nothing to pop) go: the campaigns list.
  final String listPath;

  @override
  ConsumerState<CampaignDetail> createState() => _CampaignDetailState();
}

class _CampaignDetailState extends ConsumerState<CampaignDetail> {
  /// The round chip: null is All.
  int? _round;
  bool _busy = false;

  Future<void> _run(Future<void> Function() op, String done) async {
    final t = CampaignsStrings.of(context);
    setState(() => _busy = true);
    try {
      await op();
      showStudioToast(done);
    } catch (e) {
      showStudioToast(studioErrorMessage(e, ar: t.ar));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close(Campaign c) async {
    final markRest = await askCloseCampaign(context);
    if (markRest == null || !mounted) return;
    await _run(() async {
      await ref
          .read(campaignsRepositoryProvider)
          .close(c.id, markRestNotUsed: markRest);
      ref.invalidate(campaignProvider(c.id));
      ref.invalidate(campaignListProvider);
    }, CampaignsStrings.of(context).closedDone);
  }

  Future<void> _reopen(Campaign c) async {
    await _run(() async {
      await ref.read(campaignsRepositoryProvider).reopen(c.id);
      ref.invalidate(campaignProvider(c.id));
      ref.invalidate(campaignListProvider);
    }, CampaignsStrings.of(context).reopenedDone);
  }

  /// The piece page. Wide: the panel swaps in place. Narrow: a push, so Back
  /// returns here; true when it did.
  Future<bool> _details(String pieceId) async {
    final loc = LibraryQuery(
      campaignId: widget.campaignId,
    ).toLocation(pieceId: pieceId);
    if (MediaQuery.sizeOf(context).width >= 1024) {
      context.go(loc);
      return false;
    }
    final router = GoRouter.of(context);
    await router.push<void>(loc);
    return mounted &&
        router.state.uri.path == '/library/campaign/${widget.campaignId}';
  }

  /// The quick look, over [pieces] in the order they are on the page. Details
  /// closes it and opens the piece page; Back from there returns to the video.
  Future<void> _look(List<CampaignPiece> pieces, String pieceId) async {
    var shown = pieces;
    String? at = pieceId;
    while (at != null) {
      if (!mounted) return;
      final details = await openCampaignLook(
        context,
        campaignId: widget.campaignId,
        pieces: shown,
        pieceId: at,
      );
      if (details == null || !mounted) return;
      if (!await _details(details)) return;
      // The piece may have a new version by now: same order, fresh pictures.
      try {
        final now = await ref.read(campaignProvider(widget.campaignId).future);
        final byId = {for (final p in now.pieces) p.id: p};
        shown = [
          for (final p in shown)
            if (byId[p.id]?.currentVersion?.thumb != null) byId[p.id]!,
        ];
      } catch (_) {
        return; // The campaign page under it says what went wrong.
      }
      at = shown.any((p) => p.id == details) ? details : null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    final value = ref.watch(campaignProvider(widget.campaignId));
    final c = value.valueOrNull;
    final canManage = ref.watch(canManageCampaignsProvider);
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        children: [
          PanelBar(
            title: c?.title ?? t.campaign,
            closePath: widget.listPath,
            onEdit: c != null && canManage && !c.closed
                ? () => editCampaign(context, c)
                : null,
          ),
          Expanded(
            child: StudioAsyncView<Campaign>(
              value: value,
              onRetry: () =>
                  ref.invalidate(campaignProvider(widget.campaignId)),
              isEmpty: (_) => false,
              empty: const StudioEmptyConfig(purpose: '', firstStep: ''),
              builder: (context, c) => _body(context, c),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, Campaign c) {
    final t = CampaignsStrings.of(context);
    final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
    final canManage = ref.watch(canManageCampaignsProvider);
    final canReopen = ref.watch(canReopenCampaignProvider);
    final rounds = c.rounds.isNotEmpty
        ? c.rounds
        : [for (var i = 1; i <= c.currentRound; i++) i];
    final groups = groupByIdea(c.pieces, round: _round);
    final waiting = c.totals.waiting;
    return ListView(
      key: const ValueKey('campaign-body'),
      padding: const EdgeInsets.all(StudioSpacing.gutter),
      children: [
        Text(
          c.title,
          key: const ValueKey('campaign-detail-title'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: StudioSpacing.xs),
        Text(
          '${t.kind(c.kind.wire)} · ${t.roundN(c.currentRound)}',
          key: const ValueKey('campaign-detail-kind'),
          style: StudioTextStyles.caption,
        ),
        const SizedBox(height: StudioSpacing.sm),
        CampaignPills(id: c.id, status: c.status, noDate: c.noDate),
        const SizedBox(height: StudioSpacing.md),
        _Steps(status: c.status),
        const SizedBox(height: StudioSpacing.md),
        _Facts(campaign: c),
        const SizedBox(height: StudioSpacing.md),
        Wrap(
          spacing: StudioSpacing.sm,
          runSpacing: StudioSpacing.sm,
          children: [
            if (role == StudioRole.founder && waiting > 0 && !c.closed)
              FilledButton(
                key: const ValueKey('campaign-review'),
                onPressed: () => context.go(
                  '/review?queue=approve&campaign=${Uri.encodeQueryComponent(c.id)}',
                ),
                child: Text(t.reviewThis(waiting)),
              ),
            if (canManage && !c.closed)
              OutlinedButton(
                key: const ValueKey('campaign-close'),
                onPressed: _busy ? null : () => _close(c),
                child: Text(t.closeCampaign),
              ),
            if (canReopen && c.closed)
              OutlinedButton(
                key: const ValueKey('campaign-reopen'),
                onPressed: _busy ? null : () => _reopen(c),
                child: Text(t.reopen),
              ),
          ],
        ),
        const SizedBox(height: StudioSpacing.lg),
        if (rounds.isNotEmpty)
          SingleChildScrollView(
            key: const ValueKey('campaign-rounds'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: StudioSpacing.sm,
                  ),
                  child: StudioChoiceChip(
                    key: const ValueKey('campaign-round-all'),
                    label: Text(t.allRounds),
                    selected: _round == null,
                    onSelected: (_) => setState(() => _round = null),
                  ),
                ),
                for (final n in rounds)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      end: StudioSpacing.sm,
                    ),
                    child: StudioChoiceChip(
                      key: ValueKey('campaign-round-$n'),
                      label: Text(t.roundN(n)),
                      selected: _round == n,
                      onSelected: (_) => setState(() => _round = n),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: StudioSpacing.sm),
        if (c.pieces.isEmpty)
          Padding(
            padding: const EdgeInsets.all(StudioSpacing.lg),
            child: Text(t.noPieces, key: const ValueKey('campaign-no-pieces')),
          )
        else if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.all(StudioSpacing.lg),
            child: Text(
              t.noPiecesInRound,
              key: const ValueKey('campaign-no-pieces-round'),
            ),
          ),
        for (final g in groups) ...[
          Padding(
            padding: const EdgeInsets.only(
              top: StudioSpacing.md,
              bottom: StudioSpacing.sm,
            ),
            child: Text(
              g.name ?? t.noIdea,
              key: ValueKey('campaign-group-${g.name ?? 'other'}'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          LayoutBuilder(
            builder: (context, box) {
              final cols = (box.maxWidth / 170).floor().clamp(2, 4);
              const gap = StudioSpacing.md;
              final w = (box.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final p in g.pieces)
                    SizedBox(
                      width: w,
                      child: _PieceCard(
                        piece: p,
                        onLook: () =>
                            _look([for (final g in groups) ...g.pieces], p.id),
                        onDetails: () => _details(p.id),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
        const SizedBox(height: StudioSpacing.xxl),
      ],
    );
  }
}

/// Making > In review > Ready > Live > Done, the current one marked.
class _Steps extends StatelessWidget {
  const _Steps({required this.status});

  final StudioCampaignStatus? status;

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    return Wrap(
      key: const ValueKey('campaign-steps'),
      spacing: StudioSpacing.xs,
      runSpacing: StudioSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (i, s) in campaignSteps.indexed) ...[
          if (i > 0)
            const Icon(
              Icons.chevron_right,
              size: 16,
              color: StudioColors.plumMuted,
            ),
          Semantics(
            selected: s == status,
            child: CampaignPill(
              key: ValueKey(
                s == status
                    ? 'campaign-step-current'
                    : 'campaign-step-${s.wire}',
              ),
              label: t.step(s),
              strong: s == status,
            ),
          ),
        ],
      ],
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts({required this.campaign});

  final Campaign campaign;

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    final c = campaign;
    final tot = c.totals;
    Widget row(String key, String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label, style: StudioTextStyles.caption),
          ),
          Expanded(key: ValueKey('campaign-fact-$key'), child: value),
        ],
      ),
    );
    return Column(
      key: const ValueKey('campaign-facts'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (c.flavour != null) row('flavour', t.flavour, Text(c.flavour!.name)),
        if (c.launch != null)
          row(
            'launch',
            t.launchLabel,
            Text(
              [
                c.launch!.title,
                if (c.launchDate != null && c.launchDate!.isNotEmpty)
                  c.launchDate!,
              ].join(' · '),
            ),
          ),
        if (c.owner != null) row('owner', t.owner, Text(c.owner!.fullName)),
        row(
          'approved',
          t.approvedLabel,
          Text(t.approvedOf(tot.approved, tot.pieces)),
        ),
        row('posted', t.postedLabel, Text('${tot.posted}')),
        row('in-ads', t.inAdsLabel, Text('${tot.inAds}')),
        if (c.driveFolder != null && c.driveFolder!.isNotEmpty)
          row(
            'drive',
            t.driveFolder,
            Row(
              children: [
                Expanded(
                  child: SelectableText(
                    c.driveFolder!,
                    key: const ValueKey('campaign-drive-folder'),
                  ),
                ),
                IconButton(
                  key: const ValueKey('campaign-drive-copy'),
                  tooltip: t.copyFolder,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: c.driveFolder!),
                    );
                    showStudioToast(t.driveFolderCopied);
                  },
                ),
              ],
            ),
          ),
        if (c.note != null && c.note!.isNotEmpty)
          row('note', t.note, Text(c.note!)),
      ],
    );
  }
}

/// A piece on the campaign page: the picture plays it at once (the quick look),
/// the text under it opens the piece page.
class _PieceCard extends StatelessWidget {
  const _PieceCard({
    required this.piece,
    required this.onLook,
    required this.onDetails,
  });

  final CampaignPiece piece;
  final VoidCallback onLook;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    final (label, color) = campaignPieceStateLine(t, piece);
    final thumb = piece.currentVersion?.thumb;
    return Card(
      key: ValueKey('campaign-piece-${piece.id}'),
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            label: t.playPiece(piece.title),
            child: InkWell(
              key: ValueKey('campaign-piece-play-${piece.id}'),
              borderRadius: BorderRadius.circular(StudioRadii.md),
              // Nothing to look at yet: the piece page says what is next.
              onTap: thumb == null ? onDetails : onLook,
              child: Padding(
                padding: const EdgeInsets.all(StudioSpacing.sm),
                child: AspectRatio(
                  aspectRatio: 4 / 5,
                  child: StudioThumb(
                    media: thumb,
                    width: double.infinity,
                    height: double.infinity,
                    radius: BorderRadius.circular(StudioRadii.sm),
                  ),
                ),
              ),
            ),
          ),
          InkWell(
            key: ValueKey('campaign-piece-open-${piece.id}'),
            borderRadius: BorderRadius.circular(StudioRadii.md),
            onTap: onDetails,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                StudioSpacing.sm,
                0,
                StudioSpacing.sm,
                StudioSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    piece.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: StudioSpacing.xs),
                  Wrap(
                    spacing: StudioSpacing.xs,
                    runSpacing: StudioSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (piece.hook != null && piece.hook!.isNotEmpty)
                        CampaignPill(
                          key: ValueKey('campaign-piece-hook-${piece.id}'),
                          label: piece.hook!,
                        ),
                      Text(
                        label,
                        key: ValueKey('campaign-piece-status-${piece.id}'),
                        style: StudioTextStyles.caption.copyWith(color: color),
                      ),
                    ],
                  ),
                  const SizedBox(height: StudioSpacing.sm),
                  Row(
                    children: [
                      Text(
                        t.details,
                        style: StudioTextStyles.caption.copyWith(
                          color: StudioColors.berryPink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: StudioColors.berryPink,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
