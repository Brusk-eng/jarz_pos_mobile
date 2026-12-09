import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_tokens.dart';
import '../data/pieces_repository.dart';
import '../pieces_strings.dart';

/// The one-line card on Today: "Ready to use: 6 · Waiting for you: 3". A tap
/// opens the Ready view. It says nothing while the numbers load or when the
/// server cannot answer, so Today never waits on it.
class ReadyCountCard extends ConsumerWidget {
  const ReadyCountCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(readyCountsProvider).valueOrNull;
    if (r == null) return const SizedBox.shrink();
    final s = PiecesStrings.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.gutter,
        vertical: StudioSpacing.xs,
      ),
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          key: const ValueKey('ready-count-card'),
          dense: true,
          leading: const Icon(Icons.inventory_2_outlined),
          title: Text(s.readyCard(r.ready.count, r.waiting.count)),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.go('/pieces/ready'),
        ),
      ),
    );
  }
}
