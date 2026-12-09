import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/studio_tokens.dart';
import '../data/models/studio_enums.dart';
import '../data/models/studio_models.dart';
import '../features/session/state/studio_session_notifier.dart';
import 'studio_tr.dart';

/// Things that are already out (posted pieces, published posts) are folded
/// away by default on every Studio page, under a "Posted · N" header, so the
/// screen is about what still has to happen. A tap opens the group; which
/// groups are open is remembered per person on this device.
///
/// The state is the set of group keys the person opened (an empty set is
/// "everything folded"), so a group nobody touched is always folded.
class ExpandedGroupsNotifier extends StateNotifier<Set<String>> {
  ExpandedGroupsNotifier(this._person) : super(const {}) {
    _load();
  }

  final String _person;

  String get _key => 'studio.expandedGroups.$_person';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_key);
      if (saved != null && saved.isNotEmpty && mounted) {
        state = {...state, ...saved};
      }
    } catch (_) {
      // No storage (private window): folded groups stay folded.
    }
  }

  Future<void> toggle(String groupKey) async {
    final next = {...state};
    if (!next.remove(groupKey)) next.add(groupKey);
    state = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_key, next.toList());
    } catch (_) {
      // Not remembered; still works for this visit.
    }
  }
}

final expandedGroupsProvider =
    StateNotifierProvider<ExpandedGroupsNotifier, Set<String>>((ref) {
      final me = ref.watch(studioSessionProvider).valueOrNull;
      return ExpandedGroupsNotifier(me?.user ?? 'anyone');
    });

/// A piece that is already out: stage Posted or Read.
bool isPostedStage(PieceStage? stage) =>
    stage == PieceStage.posted || stage == PieceStage.read;

bool isPostedPiece(PieceSummary piece) => isPostedStage(piece.stage);

/// A post that is already out.
bool isPublishedPost(PostSummary post) => post.status == PostStatus.published;

/// True while the group [groupKey] is folded (the default).
bool isGroupFolded(WidgetRef ref, String groupKey) =>
    !ref.watch(expandedGroupsProvider).contains(groupKey);

/// "Posted · N" with its items below it, folded until tapped.
///
/// [compact] draws the folded state as a small chip ("3 posted") for the
/// calendar's day cells instead of a full-width header.
class PostedGroup extends ConsumerWidget {
  const PostedGroup({
    super.key,
    required this.groupKey,
    required this.count,
    required this.children,
    this.compact = false,
  });

  /// Which fold this is ("pieces.list", "calendar"...): one key per screen,
  /// so opening it once opens it in every day or column of that screen.
  final String groupKey;
  final int count;
  final List<Widget> children;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (count <= 0) return const SizedBox.shrink();
    final folded = isGroupFolded(ref, groupKey);
    final theme = Theme.of(context);
    final label = compact
        ? context.tr('$count posted', '$count اتنشر')
        : context.tr('Posted · $count', 'اتنشر · $count');
    void toggle() => ref.read(expandedGroupsProvider.notifier).toggle(groupKey);
    final header = compact
        ? Align(
            alignment: AlignmentDirectional.centerStart,
            child: ActionChip(
              key: ValueKey('posted-group-$groupKey'),
              visualDensity: VisualDensity.compact,
              avatar: Icon(
                folded ? Icons.expand_more : Icons.expand_less,
                size: 16,
              ),
              label: Text(label),
              onPressed: toggle,
            ),
          )
        : InkWell(
            key: ValueKey('posted-group-$groupKey'),
            onTap: toggle,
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
                    label,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: StudioColors.plumMuted,
                    ),
                  ),
                ],
              ),
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [header, if (!folded) ...children],
    );
  }
}
