import '../../../shared/layout/studio_layout.dart';
import '../../../shared/studio_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/studio_strings.dart';
import '../../../core/router/studio_screen.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/posted_group.dart';
import '../../../shared/studio_async_view.dart';
import '../../../shared/studio_tr.dart';
import '../data/pieces_repository.dart';
import '../pieces_strings.dart';
import '../state/piece_filters.dart';
import 'piece_widgets.dart';

/// The narrowest a board column gets on a wide window; below it the board
/// scrolls sideways instead of squeezing the cards.
const double _minColumnWidth = 220;

/// A folded Posted or Read column: just its header and count.
const double _foldedColumnWidth = 64;

/// The fold key of a board column: Posted and Read fold on their own.
String _foldKey(_BoardPage p) => 'board.${p.keyName}';

bool _foldable(_BoardPage p) => isPostedStage(p.stage) || p.isRejected;

/// One entry of the board: a stage, or the Parked shelf at the end.
class _BoardPage {
  const _BoardPage({
    required this.keyName,
    required this.label,
    required this.count,
    required this.items,
    this.stage,
    this.next,
    this.loading = false,
  });

  final String keyName;
  final String label;
  final int count;
  final List<PieceSummary> items;
  final PieceStage? stage;
  final String? next;

  /// The page's pieces are still being read (the Rejected fold, once open).
  final bool loading;

  bool get isRejected => stage == PieceStage.rejected;
}

/// The Board view: one column per stage with its count, then a Parked shelf.
/// Swipeable columns on a phone, side by side on a wide screen.
class PiecesBoardView extends ConsumerStatefulWidget {
  const PiecesBoardView({super.key});

  @override
  ConsumerState<PiecesBoardView> createState() => _PiecesBoardViewState();
}

class _PiecesBoardViewState extends ConsumerState<PiecesBoardView> {
  final _pages = PageController(viewportFraction: 0.92);
  int _current = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = StudioStrings.of(context);
    final s = PiecesStrings.of(context);
    final board = ref.watch(pieceBoardProvider);
    final parked = ref.watch(parkedPiecesProvider);
    final copy = t.screen(StudioScreen.pieces);
    final expanded = ref.watch(expandedGroupsProvider);
    bool folded(_BoardPage p) =>
        _foldable(p) && !expanded.contains(_foldKey(p));
    // The Rejected fold loads its pieces only once it is open.
    final rejectedOpen = expanded.contains('board.rejected');
    final rejectedPage = rejectedOpen
        ? ref.watch(rejectedPiecesProvider)
        : null;

    return StudioAsyncView<PieceBoard>(
      value: board,
      onRetry: () => ref.invalidate(pieceBoardProvider),
      isEmpty: (b) =>
          b.total == 0 &&
          b.rejectedCount == 0 &&
          (parked.valueOrNull?.isEmpty ?? true),
      empty: StudioEmptyConfig(
        purpose: copy.purpose,
        firstStep: copy.firstStep,
      ),
      builder: (context, b) {
        final parkedItems = parked.valueOrNull ?? const <PieceSummary>[];
        final pages = [
          for (final c in b.columns)
            _BoardPage(
              keyName: c.stage.wire,
              label: stageName(context, c.stage),
              count: c.count,
              items: c.items,
              stage: c.stage,
              next: c.next,
            ),
          _BoardPage(
            keyName: 'parked',
            label: s.parkedShelf,
            count: parkedItems.length,
            items: parkedItems,
          ),
          // Rejected pieces are not a stage column: a folded group at the end,
          // hidden when there is none.
          if (b.rejectedCount > 0)
            _BoardPage(
              keyName: 'rejected',
              label: s.rejectedLabel,
              count: b.rejectedCount,
              items: rejectedPage?.valueOrNull?.items ?? const [],
              stage: PieceStage.rejected,
              next: rejectedPage?.valueOrNull?.next,
              loading: rejectedPage?.isLoading ?? false,
            ),
        ];
        return LayoutBuilder(
          builder: (context, box) {
            if (context.isWideScreen) {
              // The columns share the width; only when each would get less
              // than [_minColumnWidth] do they keep that width and scroll.
              final foldedCount = pages.where(folded).length;
              final openCount = pages.length - foldedCount;
              final inner = box.maxWidth - 2 * StudioSpacing.gutter;
              final gaps = StudioSpacing.md * (pages.length - 1);
              final fits =
                  (inner - gaps - foldedCount * _foldedColumnWidth) /
                      openCount >=
                  _minColumnWidth;
              Widget column(_BoardPage p) => _BoardColumn(
                page: p,
                showHeader: true,
                folded: folded(p),
                wide: true,
              );
              if (fits) {
                return Padding(
                  key: const ValueKey('board-wide'),
                  padding: const EdgeInsets.all(StudioSpacing.gutter),
                  child: Row(
                    children: [
                      for (final (i, p) in pages.indexed) ...[
                        if (i > 0) const SizedBox(width: StudioSpacing.md),
                        if (folded(p))
                          SizedBox(width: _foldedColumnWidth, child: column(p))
                        else
                          Expanded(child: column(p)),
                      ],
                    ],
                  ),
                );
              }
              return ListView(
                key: const ValueKey('board-wide'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(StudioSpacing.gutter),
                children: [
                  for (final p in pages)
                    SizedBox(
                      width: folded(p) ? _foldedColumnWidth : _minColumnWidth,
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(
                          end: StudioSpacing.md,
                        ),
                        child: column(p),
                      ),
                    ),
                ],
              );
            }
            return Column(
              children: [
                SizedBox(
                  height: 48,
                  child: SingleChildScrollView(
                    key: const ValueKey('board-tabs'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: StudioSpacing.gutter,
                    ),
                    child: Row(
                      children: [
                        for (final (i, p) in pages.indexed)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(
                              end: StudioSpacing.sm,
                            ),
                            child: StudioChoiceChip(
                              key: ValueKey('board-tab-${p.keyName}'),
                              label: Text('${p.label} ${p.count}'),
                              selected: i == _current,
                              onSelected: (_) {
                                _pages.animateToPage(
                                  i,
                                  duration: const Duration(milliseconds: 200),
                                  curve: Curves.easeOut,
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: PageView.builder(
                    key: const ValueKey('board-pages'),
                    controller: _pages,
                    itemCount: pages.length,
                    onPageChanged: (i) => setState(() => _current = i),
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: StudioSpacing.xs,
                      ),
                      child: _BoardColumn(
                        page: pages[i],
                        showHeader: false,
                        folded: folded(pages[i]),
                        wide: false,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _BoardColumn extends ConsumerStatefulWidget {
  const _BoardColumn({
    required this.page,
    required this.showHeader,
    this.folded = false,
    this.wide = false,
  });

  final _BoardPage page;
  final bool showHeader;

  /// A Posted or Read column the person has not opened: a narrow header on a
  /// wide screen, one tap-to-open line on a phone.
  final bool folded;
  final bool wide;

  @override
  ConsumerState<_BoardColumn> createState() => _BoardColumnState();
}

class _BoardColumnState extends ConsumerState<_BoardColumn> {
  final _more = <PieceSummary>[];
  String? _next;
  bool _usedNext = false;
  bool _loading = false;

  String? get _cursor => _usedNext ? _next : widget.page.next;

  @override
  void didUpdateWidget(_BoardColumn old) {
    super.didUpdateWidget(old);
    // The board was reloaded: forget the extra pages fetched on top of it.
    if (!identical(old.page.items, widget.page.items)) {
      _more.clear();
      _usedNext = false;
      _next = null;
    }
  }

  Future<void> _loadMore() async {
    final stage = widget.page.stage;
    final cursor = _cursor;
    if (stage == null || cursor == null || _loading) return;
    setState(() => _loading = true);
    try {
      final f = ref.read(pieceFiltersProvider);
      final page = await ref
          .read(piecesRepositoryProvider)
          .list(
            stage: stage.wire,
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
    final s = PiecesStrings.of(context);
    final p = widget.page;
    final shown = [
      ...p.items,
      ..._more.where((m) => !p.items.any((x) => x.id == m.id)),
    ];
    final foldLabel = '${p.label} · ${p.count}';
    void toggleFold() =>
        ref.read(expandedGroupsProvider.notifier).toggle(_foldKey(p));
    if (widget.folded) {
      final label = Text(
        foldLabel,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(color: StudioColors.plumMuted),
      );
      return InkWell(
        key: ValueKey('board-fold-${p.keyName}'),
        onTap: toggleFold,
        child: widget.wide
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: StudioSpacing.sm),
                child: Column(
                  children: [
                    const Icon(Icons.chevron_right, size: 20),
                    const SizedBox(height: StudioSpacing.sm),
                    Expanded(child: RotatedBox(quarterTurns: 1, child: label)),
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsets.all(StudioSpacing.md),
                child: Row(
                  children: [
                    const Icon(Icons.chevron_right, size: 20),
                    const SizedBox(width: StudioSpacing.xs),
                    label,
                  ],
                ),
              ),
      );
    }
    return Column(
      key: ValueKey('board-column-${p.keyName}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showHeader)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: StudioSpacing.sm),
            child: _foldable(p)
                ? InkWell(
                    key: ValueKey('board-unfold-${p.keyName}'),
                    onTap: toggleFold,
                    child: Row(
                      children: [
                        const Icon(Icons.expand_more, size: 20),
                        Text(
                          '${p.label} (${p.count})',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ],
                    ),
                  )
                : Text(
                    '${p.label} (${p.count})',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
          ),
        Expanded(
          child: shown.isEmpty && p.loading
              ? const Center(child: CircularProgressIndicator())
              : shown.isEmpty
              ? Center(
                  child: Text(
                    s.emptyColumn,
                    key: ValueKey('board-empty-${p.keyName}'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(
                    StudioSpacing.xs,
                    StudioSpacing.sm,
                    StudioSpacing.xs,
                    StudioSpacing.xl,
                  ),
                  children: [
                    if (_foldable(p) && !widget.showHeader)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: ValueKey('board-unfold-${p.keyName}'),
                          onPressed: toggleFold,
                          icon: const Icon(Icons.expand_less, size: 18),
                          label: Text(context.tr('Fold', 'اقفل')),
                        ),
                      ),
                    for (final piece in shown)
                      PieceCard(
                        piece: piece,
                        dimmed: p.isRejected,
                        onTap: () => context.push('/pieces/${piece.id}'),
                      ),
                    if (_cursor != null)
                      Center(
                        child: TextButton(
                          key: ValueKey('board-more-${p.keyName}'),
                          onPressed: _loading ? null : _loadMore,
                          child: Text(s.showMore),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
