import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/roles/studio_role.dart';
import '../core/theme/studio_tokens.dart';
import '../features/session/state/studio_session_notifier.dart';
import 'studio_tr.dart';

/// The one "Hide stories" switch every Studio list reads (Pieces, Calendar,
/// Today, the review feeds and the Library). It is kept per person on this
/// device, so it survives a reload. Until the person touches it, the role
/// decides: on for the founder and the lead (stories are the story lead's
/// work), off for everyone else.
///
/// The server does the hiding (`exclude_format=story`), so a paged list stays
/// full and every count leaves stories out too.
bool hideStoriesDefault(StudioRole? role) =>
    role == StudioRole.founder || role == StudioRole.lead;

class HideStoriesNotifier extends StateNotifier<bool> {
  HideStoriesNotifier(this._person, StudioRole? role)
    : _default = hideStoriesDefault(role),
      super(hideStoriesDefault(role)) {
    _load();
  }

  final String _person;
  final bool _default;

  String get _key => 'studio.hideStories.$_person';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_key);
      if (saved != null && saved != _default && mounted) state = saved;
    } catch (_) {
      // No storage (private window): the role's default stays.
    }
  }

  Future<void> set(bool hidden) async {
    state = hidden;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, hidden);
    } catch (_) {
      // Not remembered; still works for this visit.
    }
  }
}

final hideStoriesProvider = StateNotifierProvider<HideStoriesNotifier, bool>((
  ref,
) {
  final me = ref.watch(studioSessionProvider).valueOrNull;
  return HideStoriesNotifier(me?.user ?? 'anyone', me?.primaryRole);
});

/// What goes in `exclude_format`: `story` while stories are hidden, else null
/// (nothing is sent and the server leaves nothing out). Watch it wherever a
/// list is fetched, so the list is read again when the switch moves.
final excludeFormatProvider = Provider<String?>(
  (ref) => ref.watch(hideStoriesProvider) ? 'story' : null,
);

/// The small chip every screen shows: "Hide stories" when they are visible,
/// "Stories hidden · Show" when they are not, so nobody thinks they are lost.
class HideStoriesChip extends ConsumerWidget {
  const HideStoriesChip({super.key, this.padding});

  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideStoriesProvider);
    final label = hidden
        ? context.tr('Stories hidden · Show', 'الـ Stories مخفية · إظهار')
        : context.tr('Hide stories', 'إخفاء الـ Stories');
    final chip = ActionChip(
      key: const ValueKey('hide-stories-chip'),
      avatar: Icon(
        hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        size: 16,
      ),
      label: Text(label),
      materialTapTargetSize: MaterialTapTargetSize.padded,
      onPressed: () => ref.read(hideStoriesProvider.notifier).set(!hidden),
    );
    return Padding(
      padding:
          padding ??
          const EdgeInsets.symmetric(
            horizontal: StudioSpacing.gutter,
            vertical: StudioSpacing.xs,
          ),
      child: Align(alignment: AlignmentDirectional.centerStart, child: chip),
    );
  }
}
