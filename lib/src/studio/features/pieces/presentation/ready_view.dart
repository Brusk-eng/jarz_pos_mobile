import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/studio_async_view.dart';
import '../../calendar/presentation/calendar_widgets.dart';
import '../data/pieces_repository.dart';
import '../pieces_strings.dart';
import 'piece_widgets.dart';

/// The order the formats are grouped in inside a section. Stories come last
/// and only show while they are not hidden.
const readyFormatOrder = [
  PieceFormat.staticValue,
  PieceFormat.carousel,
  PieceFormat.reel,
  PieceFormat.trial,
  PieceFormat.story,
];

/// The Ready view: what can be used now, what waits for the founder's tap and
/// what goes out in the next 14 days. Each section is grouped by format, with
/// the count in every header and a thumbnail of the current version.
class PiecesReadyView extends ConsumerWidget {
  const PiecesReadyView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = PiecesStrings.of(context);
    final ready = ref.watch(readyViewProvider);
    return StudioAsyncView<ReadyView>(
      value: ready,
      onRetry: () => ref.invalidate(readyViewProvider),
      isEmpty: (r) => false,
      empty: StudioEmptyConfig(
        purpose: s.readyNothing,
        firstStep: s.readyNothing,
        icon: Icons.inventory_2_outlined,
      ),
      builder: (context, r) => RefreshIndicator(
        onRefresh: () async => ref.refresh(readyViewProvider.future),
        child: ListView(
          key: const ValueKey('ready-list'),
          padding: const EdgeInsets.all(StudioSpacing.gutter),
          children: [
            _PieceSection(
              keyName: 'ready-use',
              title: s.readyToUse,
              section: r.ready,
            ),
            _PieceSection(
              keyName: 'ready-waiting',
              title: s.waitingForTap,
              section: r.waiting,
            ),
            _PostSection(title: s.next14Days, section: r.next14),
          ],
        ),
      ),
    );
  }
}

Widget _sectionHeader(BuildContext context, String title, int count, Key key) {
  final textTheme = Theme.of(context).textTheme;
  return Padding(
    key: key,
    padding: const EdgeInsets.only(
      top: StudioSpacing.md,
      bottom: StudioSpacing.sm,
    ),
    child: Text('$title · $count', style: textTheme.titleMedium),
  );
}

Widget _formatHeader(BuildContext context, PieceFormat f, int count, Key key) {
  final s = PiecesStrings.of(context);
  return Padding(
    key: key,
    padding: const EdgeInsets.only(
      top: StudioSpacing.sm,
      bottom: StudioSpacing.xs,
    ),
    child: Text(
      '${s.format(f)} · $count',
      style: Theme.of(context).textTheme.labelLarge,
    ),
  );
}

Map<PieceFormat, List<T>> _byFormat<T>(
  Iterable<T> items,
  PieceFormat Function(T) formatOf,
) {
  final out = <PieceFormat, List<T>>{};
  for (final f in readyFormatOrder) {
    final mine = items.where((i) => formatOf(i) == f).toList();
    if (mine.isNotEmpty) out[f] = mine;
  }
  // A format the app does not know yet still shows, last.
  final rest = items
      .where((i) => !readyFormatOrder.contains(formatOf(i)))
      .toList();
  if (rest.isNotEmpty) out[PieceFormat.unknown] = rest;
  return out;
}

class _PieceSection extends StatelessWidget {
  const _PieceSection({
    required this.keyName,
    required this.title,
    required this.section,
  });

  final String keyName;
  final String title;
  final ReadyPieces section;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final groups = _byFormat<PieceSummary>(section.items, (p) => p.format);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(context, title, section.count, ValueKey('$keyName-h')),
        if (section.items.isEmpty)
          Text(s.readyNothing, style: Theme.of(context).textTheme.bodySmall),
        for (final e in groups.entries) ...[
          _formatHeader(
            context,
            e.key,
            e.value.length,
            ValueKey('$keyName-${e.key.name}'),
          ),
          for (final p in e.value) PieceCard(piece: p),
        ],
      ],
    );
  }
}

class _PostSection extends StatelessWidget {
  const _PostSection({required this.title, required this.section});

  final String title;
  final ReadyPosts section;

  @override
  Widget build(BuildContext context) {
    final s = PiecesStrings.of(context);
    final groups = _byFormat<PostSummary>(
      section.items,
      (p) =>
          p.piece?.format ??
          (p.channel == PostChannel.story
              ? PieceFormat.story
              : PieceFormat.unknown),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          context,
          title,
          section.count,
          const ValueKey('ready-next14-h'),
        ),
        if (section.items.isEmpty)
          Text(s.readyNothing, style: Theme.of(context).textTheme.bodySmall),
        for (final e in groups.entries) ...[
          _formatHeader(
            context,
            e.key,
            e.value.length,
            ValueKey('ready-next14-${e.key.name}'),
          ),
          for (final p in e.value)
            PostTile(post: p, showDate: true, dense: true),
        ],
      ],
    );
  }
}
