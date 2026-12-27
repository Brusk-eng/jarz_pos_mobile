import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/media/media_strings.dart';
import '../../../shared/media/studio_media_viewer.dart';
import '../../../shared/media/studio_media_widgets.dart' show StudioThumb;
import '../../review/data/review_repository.dart' show versionProvider;
import '../../review/presentation/review_helpers.dart' show versionMedia;
import '../campaigns_data.dart';
import '../campaigns_strings.dart';
import 'campaign_widgets.dart';

/// A real route, like the media viewer, so one back closes it.
const campaignLookPath = '/campaign-look';

class CampaignLookArgs {
  const CampaignLookArgs({
    required this.campaignId,
    required this.pieces,
    required this.pieceId,
  });

  final String campaignId;

  /// In the order to swipe through; each has a picture or a video.
  final List<CampaignPiece> pieces;

  /// The one to open on.
  final String pieceId;
}

/// Add it once, at the top level of the router. Opened without its pieces (a
/// reload on its address) it goes to Today.
GoRoute campaignLookRoute() => GoRoute(
  path: campaignLookPath,
  redirect: (_, state) => state.extra is CampaignLookArgs ? null : '/today',
  pageBuilder: (_, state) => CustomTransitionPage<String>(
    key: state.pageKey,
    fullscreenDialog: true,
    transitionDuration: const Duration(milliseconds: 180),
    child: CampaignQuickLook(args: state.extra! as CampaignLookArgs),
    transitionsBuilder: (_, anim, _, child) =>
        FadeTransition(opacity: anim, child: child),
  ),
);

/// Opens the quick look on [pieceId]. Returns the piece whose Details was
/// pressed, or null when it was just closed.
Future<String?> openCampaignLook(
  BuildContext context, {
  required String campaignId,
  required List<CampaignPiece> pieces,
  required String pieceId,
}) => GoRouter.of(context).push<String>(
  campaignLookPath,
  extra: CampaignLookArgs(
    campaignId: campaignId,
    pieces: [
      for (final p in pieces)
        if (p.currentVersion?.thumb != null) p,
    ],
    pieceId: pieceId,
  ),
);

/// Full screen, one piece after the other: swipe for the next one of the
/// campaign, jump between the hooks of the same idea from the bar at the
/// bottom, or press Details for the piece page.
class CampaignQuickLook extends ConsumerStatefulWidget {
  const CampaignQuickLook({super.key, required this.args});

  final CampaignLookArgs args;

  @override
  ConsumerState<CampaignQuickLook> createState() => _CampaignQuickLookState();
}

class _CampaignQuickLookState extends ConsumerState<CampaignQuickLook> {
  late final List<CampaignPiece> _pieces = widget.args.pieces;
  late final int _first = _pieces
      .indexWhere((p) => p.id == widget.args.pieceId)
      .clamp(0, _pieces.length - 1);

  /// Where we are in [_items].
  late int _index = _first;

  /// All the slides of the carousels and stories read so far. The campaign
  /// itself only carries the first one.
  final Map<String, List<StudioMedia>> _slides = {};
  final Set<String> _loading = {};

  @override
  void initState() {
    super.initState();
    _loadSlidesAround(_first);
  }

  List<({int piece, int slide, StudioMedia media})> get _items => [
    for (final (i, p) in _pieces.indexed)
      for (final (s, m)
          in (_slides[p.id] ?? [p.currentVersion!.thumb!]).indexed)
        (piece: i, slide: s, media: m),
  ];

  void _loadSlidesAround(int piece) {
    _loadSlides(piece);
    if (piece + 1 < _pieces.length) _loadSlides(piece + 1);
  }

  Future<void> _loadSlides(int piece) async {
    final p = _pieces[piece];
    if (p.format != PieceFormat.carousel && p.format != PieceFormat.story) {
      return;
    }
    if (_slides.containsKey(p.id) || !_loading.add(p.id)) return;
    try {
      final media = versionMedia(
        await ref.read(versionProvider(p.currentVersion!.id).future),
      );
      // Only ever added at or after the piece on screen, so the page under the
      // finger does not move. Swiped past already: read again on the way back.
      if (mounted && media.length > 1 && piece >= _items[_index].piece) {
        setState(() => _slides[p.id] = media);
      }
    } catch (_) {
      // The first slide stays; Details still opens the whole piece.
    } finally {
      _loading.remove(p.id);
    }
  }

  void _onIndex(int i) {
    setState(() => _index = i);
    _loadSlidesAround(_items[i].piece);
  }

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    final items = _items;
    final at = items[_index];
    final slides = _slides[_pieces[at.piece].id]?.length ?? 1;
    // The status follows an approval made from Details.
    final live = ref
        .watch(campaignProvider(widget.args.campaignId))
        .valueOrNull
        ?.pieces;
    final shown = _pieces[at.piece];
    final piece = live?.where((p) => p.id == shown.id).firstOrNull ?? shown;
    return StudioMediaViewer(
      items: [for (final i in items) i.media],
      initialIndex: _first,
      onIndexChanged: _onIndex,
      counter: [
        MediaStrings.of(context).itemOf(at.piece + 1, _pieces.length),
        if (slides > 1) t.slideOf(at.slide + 1, slides),
      ].join(' · '),
      footer: (context, goTo) => _LookBar(
        piece: piece,
        hooks: _hooksOf(shown),
        onPick: (p) =>
            goTo(items.indexWhere((i) => _pieces[i.piece].id == p.id)),
        onDetails: () => Navigator.of(context).pop(shown.id),
      ),
    );
  }

  /// The pieces of the same idea, [p] included; empty when it stands alone.
  List<CampaignPiece> _hooksOf(CampaignPiece p) {
    final idea = p.ideaGroup;
    if (idea == null || idea.trim().isEmpty) return const [];
    final same = [
      for (final o in _pieces)
        if (o.ideaGroup == idea) o,
    ];
    return same.length > 1 ? same : const [];
  }
}

/// Title, status and Details, over the hooks of the same idea.
class _LookBar extends StatelessWidget {
  const _LookBar({
    required this.piece,
    required this.hooks,
    required this.onPick,
    required this.onDetails,
  });

  final CampaignPiece piece;
  final List<CampaignPiece> hooks;
  final ValueChanged<CampaignPiece> onPick;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          StudioSpacing.md,
          StudioSpacing.sm,
          StudioSpacing.md,
          StudioSpacing.sm,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        piece.title,
                        key: const ValueKey('look-title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        campaignPieceStateLine(t, piece).$1,
                        key: const ValueKey('look-status'),
                        style: StudioTextStyles.caption.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: StudioSpacing.sm),
                OutlinedButton(
                  key: const ValueKey('look-details'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  onPressed: onDetails,
                  child: Text(t.details),
                ),
              ],
            ),
            if (hooks.isNotEmpty) ...[
              const SizedBox(height: StudioSpacing.sm),
              SingleChildScrollView(
                key: const ValueKey('look-hooks'),
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (i, h) in hooks.indexed)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          end: StudioSpacing.sm,
                        ),
                        child: _HookChip(
                          piece: h,
                          label: (h.hook ?? '').isEmpty ? '${i + 1}' : h.hook!,
                          selected: h.id == piece.id,
                          onTap: () => onPick(h),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HookChip extends StatelessWidget {
  const _HookChip({
    required this.piece,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final CampaignPiece piece;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Only the picture: the play badge would cover a thumb this small.
    final thumb = piece.currentVersion?.thumb?.copyWith(kind: MediaKind.image);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? StudioColors.berryPink : const Color(0xFF2A2A2A),
        borderRadius: BorderRadius.circular(StudioRadii.sm),
        child: InkWell(
          key: ValueKey('look-hook-${piece.id}'),
          borderRadius: BorderRadius.circular(StudioRadii.sm),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StudioThumb(media: thumb, width: 34, height: 44),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: StudioSpacing.sm,
                  ),
                  child: Text(
                    label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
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
