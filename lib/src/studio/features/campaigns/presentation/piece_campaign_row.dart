import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_models.dart';
import '../campaigns_data.dart';
import '../campaigns_strings.dart';
import 'campaign_forms.dart';

/// The campaign line of the piece panel: the campaign's title (tap opens it)
/// and, for the founder and the lead, a pencil to move the piece to another
/// campaign. [onMove] does the write with the picked campaign id.
class PieceCampaignRow extends ConsumerWidget {
  const PieceCampaignRow({
    super.key,
    required this.piece,
    required this.onMove,
  });

  final StudioPiece piece;
  final Future<void> Function(String campaignId) onMove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = CampaignsStrings.of(context);
    final canMove = ref.watch(canManageCampaignsProvider);
    final id = piece.campaign;
    if (id == null && !canMove) return const SizedBox.shrink();
    final title = piece.campaignTitle ?? id;
    Future<void> move() async {
      final picked = await pickCampaign(context, currentId: id);
      if (picked == null || picked == id) return;
      await onMove(picked);
    }

    return Padding(
      padding: const EdgeInsets.only(top: StudioSpacing.sm),
      child: Row(
        key: const ValueKey('piece-campaign-row'),
        children: [
          Text('${t.campaign}: ', style: StudioTextStyles.caption),
          Expanded(
            child: id == null
                ? Text(
                    t.noCampaign,
                    key: const ValueKey('piece-campaign-none'),
                    style: StudioTextStyles.caption,
                  )
                : InkWell(
                    key: const ValueKey('piece-campaign-link'),
                    onTap: () {
                      final loc = '/library/campaign/$id?view=campaigns';
                      if (MediaQuery.sizeOf(context).width >= 1024) {
                        context.go(loc);
                      } else {
                        context.push(loc);
                      }
                    },
                    child: Text(
                      title!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: StudioColors.berryPink,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
          ),
          if (canMove)
            IconButton(
              key: const ValueKey('piece-campaign-move'),
              tooltip: t.movePiece,
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_outlined, size: 18),
              onPressed: move,
            ),
        ],
      ),
    );
  }
}
