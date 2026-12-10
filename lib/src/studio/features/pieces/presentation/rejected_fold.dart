import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/posted_group.dart';
import '../data/pieces_repository.dart';
import '../pieces_strings.dart';
import '../state/piece_filters.dart';
import 'piece_widgets.dart';

/// "Rejected · N", folded at the end of the List until tapped. The pieces load
/// only when it opens (`pieces.list(stage=Rejected)`, same filters as the list)
/// and are drawn faded; a tap opens the piece. Nothing is drawn when N is 0.
class RejectedFoldGroup extends ConsumerStatefulWidget {
  const RejectedFoldGroup({
    super.key,
    required this.count,
    this.groupKey = 'pieces.list.rejected',
    this.onOpen,
  });

  final int count;
  final String groupKey;

  /// Opens a piece (the wide List opens it beside the list).
  final void Function(String id)? onOpen;

  @override
  ConsumerState<RejectedFoldGroup> createState() => _RejectedFoldGroupState();
}

class _RejectedFoldGroupState extends ConsumerState<RejectedFoldGroup> {
  final _more = <PieceSummary>[];
  String? _next;
  bool _usedNext = false;
  bool _loading = false;

  Future<void> _loadMore(String cursor) async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final f = ref.read(pieceFiltersProvider);
      final page = await ref
          .read(piecesRepositoryProvider)
          .list(
            stage: PieceStage.rejected.wire,
            assignee: f.assignee,
            format: f.format,
            q: f.q.isEmpty ? null : f.q,
            situation: f.situation,
            batch: f.batch,
            week: f.week,
            verdict: f.verdict,
            route: f.route,
            readyForAds: f.readyForAds,
            needsVerdict: f.needsVerdict,
            sort: f.sort,
            after: cursor,
          );
      if (!mounted) return;
      setState(() {
        _more.addAll(page.items);
        _next = page.next;
        _usedNext = true;
      });
    } catch (e) {
      if (mounted) showSnack(context, PiecesStrings.of(context).error(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.count <= 0) return const SizedBox.shrink();
    final s = PiecesStrings.of(context);
    final folded = isGroupFolded(ref, widget.groupKey);
    final theme = Theme.of(context);
    final header = InkWell(
      key: ValueKey('rejected-group-${widget.groupKey}'),
      onTap: () =>
          ref.read(expandedGroupsProvider.notifier).toggle(widget.groupKey),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: StudioSpacing.sm,
          horizontal: StudioSpacing.xs,
        ),
        child: Row(
          children: [
            Icon(
              folded ? Icons.chevron_right : Icons.expand_more,
              size: 20,
              color: StudioColors.plumMuted,
            ),
            const SizedBox(width: StudioSpacing.xs),
            Text(
              s.rejectedFold(widget.count),
              style: theme.textTheme.titleSmall?.copyWith(
                color: StudioColors.plumMuted,
              ),
            ),
          ],
        ),
      ),
    );
    if (folded) return header;
    final first = ref.watch(rejectedPiecesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        first.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(StudioSpacing.md),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(StudioSpacing.md),
            child: Text(s.error(e)),
          ),
          data: (page) {
            final shown = [
              ...page.items,
              ..._more.where((m) => !page.items.any((x) => x.id == m.id)),
            ];
            final cursor = _usedNext ? _next : page.next;
            return Column(
              key: const ValueKey('rejected-list'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final piece in shown)
                  PieceCard(
                    piece: piece,
                    dimmed: true,
                    onTap: () => widget.onOpen != null
                        ? widget.onOpen!(piece.id)
                        : context.push('/pieces/${piece.id}'),
                  ),
                if (cursor != null)
                  Center(
                    child: TextButton(
                      key: const ValueKey('rejected-more'),
                      onPressed: _loading ? null : () => _loadMore(cursor),
                      child: Text(s.showMore),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
