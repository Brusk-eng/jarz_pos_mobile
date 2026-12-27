import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/roles/studio_role.dart';
import '../../../core/theme/studio_theme.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../data/studio_error.dart';
import '../../../shared/media/media_strings.dart';
import '../../../shared/media/studio_media_viewer.dart';
import '../../../shared/media/studio_media_widgets.dart' show StudioThumb;
import '../../../shared/studio_error_text.dart';
import '../../../shared/studio_toast.dart';
import '../../review/data/review_repository.dart' show versionProvider;
import '../../review/presentation/review_helpers.dart'
    show can, showGateProblems, versionMedia;
import '../../review/presentation/review_sheets.dart' show showSendBackSheet;
import '../../review/review_strings.dart';
import '../../review/state/action_outcome.dart';
import '../../review_ws/review_ws_data.dart';
import '../../review_ws/review_ws_strings.dart';
import '../../session/state/studio_session_notifier.dart';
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
/// bottom, approve or send back what waits (the same calls, rules and Undo as
/// Review), or press Details for the piece page.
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
  final Set<String> _slidesFailed = {};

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

  bool _hasSlides(CampaignPiece p) =>
      p.format == PieceFormat.carousel || p.format == PieceFormat.story;

  /// Everything there is to see of [p] can be swiped through. Until then it is
  /// not approved from here: only its first slide is on screen.
  bool _allShown(CampaignPiece p) =>
      !_hasSlides(p) || _slides.containsKey(p.id);

  Future<void> _loadSlides(int piece) async {
    final p = _pieces[piece];
    if (!_hasSlides(p)) return;
    if (_slides.containsKey(p.id) || !_loading.add(p.id)) return;
    final version = versionProvider(p.currentVersion!.id);
    if (_slidesFailed.contains(p.id)) {
      // The provider keeps its error until it is asked to read again.
      ref.invalidate(version);
      _slidesFailed.remove(p.id);
    }
    try {
      final media = versionMedia(await ref.read(version.future));
      // Only ever added at or after the piece on screen, so the page under the
      // finger does not move. Swiped past already: read again on the way back.
      if (mounted && media.isNotEmpty && piece >= _items[_index].piece) {
        setState(() => _slides[p.id] = media);
      }
    } catch (_) {
      // The first slide stays, with "Try again" in place of the decision.
      if (mounted) setState(() => _slidesFailed.add(p.id));
    } finally {
      _loading.remove(p.id);
    }
  }

  void _onIndex(int i) {
    setState(() => _index = i);
    _loadSlidesAround(_items[i].piece);
  }

  /// Decided here: no longer waiting, before the campaign is read again.
  final Set<String> _decided = {};

  /// The version a decision is being sent for.
  String? _busy;

  final _barKey = GlobalKey();

  ReviewItemArgs _itemArgs(CampaignPiece p) => ReviewItemArgs(
    p.currentVersion!.id,
    ReviewQueueKey.approve,
    campaign: widget.args.campaignId,
  );

  /// [p] as the server has it now; the one it opened with until then.
  CampaignPiece _live(CampaignPiece p) =>
      ref
          .read(campaignProvider(widget.args.campaignId))
          .valueOrNull
          ?.pieces
          .where((o) => o.id == p.id)
          .firstOrNull ??
      p;

  /// It waits for a decision, on the very version that is on screen.
  bool _waits(CampaignPiece p) {
    final live = _live(p);
    return live.waiting &&
        live.currentVersion?.id == p.currentVersion?.id &&
        !_decided.contains(p.currentVersion?.id);
  }

  /// Floated above the bar, so it never covers the buttons. Works after this
  /// page is closed too: a decision never fails, or lands, in silence.
  void _toast(String text, {Duration? duration, SnackBarAction? action}) =>
      showStudioToast(
        text,
        duration: duration,
        action: action,
        bottomInset: mounted ? _barKey.currentContext?.size?.height ?? 0 : 0,
      );

  void _toastFailure(ActionOutcome out, {required bool ar}) => _toast(
    studioErrorMessage(out.error ?? const StudioUnknownError('failed'), ar: ar),
    duration: studioErrorToastDuration,
  );

  Future<void> _approve(
    CampaignPiece p,
    ReviewItemData d,
    ValueChanged<int> goTo,
  ) => _decide(
    p,
    () => ref.read(reviewWsActionsProvider).approve(d),
    ReviewWsStrings.of(context).approved,
    goTo,
  );

  Future<void> _sendBack(
    CampaignPiece p,
    ReviewItemData d,
    ValueChanged<int> goTo,
  ) async {
    final done = ReviewWsStrings.of(context).sentBack;
    final reason = await showSendBackSheet(context);
    if (reason == null || !mounted) return;
    await _decide(
      p,
      () => ref.read(reviewWsActionsProvider).sendBack(d, reason),
      done,
      goTo,
    );
  }

  Future<void> _decide(
    CampaignPiece p,
    Future<ActionOutcome> Function() send,
    String doneText,
    ValueChanged<int> goTo,
  ) async {
    if (_busy != null) return;
    final id = p.currentVersion!.id;
    final t = ReviewWsStrings.of(context);
    // Undo and the refresh still work when this page is closed by then.
    final container = ProviderScope.containerOf(context, listen: false);
    final campaign = campaignProvider(widget.args.campaignId);
    setState(() => _busy = id);
    final out = await send();
    if (out.ok) container.invalidate(campaign);
    if (mounted) {
      setState(() {
        _busy = null;
        if (out.ok) _decided.add(id);
      });
    }
    if (!out.ok) {
      // It may have changed under us: read it again before the next try.
      container.invalidate(reviewItemProvider(_itemArgs(p)));
      if (mounted && out.failure == ActionFailure.gateFailed) {
        await showGateProblems(
          context,
          ReviewStrings.of(context),
          out.problems,
        );
      } else {
        _toastFailure(out, ar: t.ar);
      }
      return;
    }
    _toast(
      doneText,
      duration: const Duration(seconds: 8),
      action: SnackBarAction(
        label: t.undo,
        onPressed: () => _undo(container, p, t, goTo),
      ),
    );
    if (mounted) _toNextWaiting(p, goTo);
  }

  Future<void> _undo(
    ProviderContainer container,
    CampaignPiece p,
    ReviewWsStrings t,
    ValueChanged<int> goTo,
  ) async {
    final id = p.currentVersion!.id;
    final out = await container.read(reviewWsActionsProvider).undo(id);
    if (out.ok) {
      container.invalidate(campaignProvider(widget.args.campaignId));
      container.invalidate(reviewItemProvider);
    }
    if (!out.ok) {
      _toastFailure(out, ar: t.ar);
      return;
    }
    if (mounted) {
      setState(() => _decided.remove(id));
      goTo(_firstItemOf(p));
    }
    _toast(t.undone);
  }

  int _firstItemOf(CampaignPiece p) =>
      _items.indexWhere((i) => _pieces[i.piece].id == p.id);

  /// The next piece that waits, after [p] and then from the start; stays put
  /// when none does, or when the person already moved on.
  void _toNextWaiting(CampaignPiece p, ValueChanged<int> goTo) {
    final at = _items[_index].piece;
    if (_pieces[at].id != p.id) return;
    for (var step = 1; step < _pieces.length; step++) {
      final next = _pieces[(at + step) % _pieces.length];
      if (_waits(next)) return goTo(_firstItemOf(next));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = CampaignsStrings.of(context);
    final items = _items;
    final at = items[_index];
    final slides = _slides[_pieces[at.piece].id]?.length ?? 1;
    // The status follows an approval, made here or from Details.
    ref.watch(campaignProvider(widget.args.campaignId));
    final shown = _pieces[at.piece];
    final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
    // The founder, and the lead for statics: the server's own answer per
    // version says which buttons there are.
    final decides =
        (role == StudioRole.founder || role == StudioRole.lead) &&
        _waits(shown);
    final decision = decides
        ? ref.watch(reviewItemProvider(_itemArgs(shown)))
        : null;
    return StudioMediaViewer(
      items: [for (final i in items) i.media],
      initialIndex: _first,
      onIndexChanged: _onIndex,
      counter: [
        MediaStrings.of(context).itemOf(at.piece + 1, _pieces.length),
        if (slides > 1) t.slideOf(at.slide + 1, slides),
      ].join(' · '),
      footer: (context, goTo) => _LookBar(
        key: _barKey,
        piece: _live(shown),
        hooks: _hooksOf(shown),
        onPick: (p) => goTo(_firstItemOf(p)),
        onDetails: () => Navigator.of(context).pop(shown.id),
        decision: decision == null
            ? null
            : _DecisionRow(
                item: decision,
                allShown: _allShown(shown),
                slidesFailed: _slidesFailed.contains(shown.id),
                busy: _busy != null,
                onApprove: (d) => _approve(shown, d, goTo),
                onSendBack: (d) => _sendBack(shown, d, goTo),
                onRetry: () {
                  if (decision.hasError) {
                    ref.invalidate(reviewItemProvider(_itemArgs(shown)));
                  }
                  _loadSlides(at.piece);
                },
              ),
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

/// Title, status and Details, over the hooks of the same idea and, for a piece
/// that waits, the decision.
class _LookBar extends StatelessWidget {
  const _LookBar({
    super.key,
    required this.piece,
    required this.hooks,
    required this.onPick,
    required this.onDetails,
    this.decision,
  });

  final Widget? decision;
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
            if (decision != null) ...[
              const SizedBox(height: StudioSpacing.sm),
              decision!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Send back and Approve, each only when the server lists it on the version.
/// Approve is off, with the server's reason, while it is not ready.
class _DecisionRow extends StatelessWidget {
  const _DecisionRow({
    required this.item,
    required this.allShown,
    required this.slidesFailed,
    required this.busy,
    required this.onApprove,
    required this.onSendBack,
    required this.onRetry,
  });

  final AsyncValue<ReviewItemData> item;

  /// False while only the first slide of a carousel or story is there.
  final bool allShown;
  final bool slidesFailed;
  final bool busy;
  final ValueChanged<ReviewItemData> onApprove;
  final ValueChanged<ReviewItemData> onSendBack;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = ReviewWsStrings.of(context);
    final d = item.valueOrNull;
    if (slidesFailed || (d == null && item.hasError)) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          key: const ValueKey('look-decision-retry'),
          onPressed: onRetry,
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          icon: const Icon(Icons.refresh, size: 18),
          label: Text(MediaStrings.of(context).tryAgain),
        ),
      );
    }
    // While it loads both show, off, so the video does not change size.
    final canApprove = d == null || can(d.version, 'approve');
    final canFix = d == null || can(d.version, 'fix');
    if (!canApprove && !canFix) return const SizedBox.shrink();
    final off = d == null || busy || item.isLoading;
    final problems = d?.approveProblems ?? const <ApproveProblem>[];
    final reason = d?.hardYesReason ?? '';
    final line = canApprove && problems.isNotEmpty
        ? problems.map((p) => p.line).join('\n')
        : d != null && d.needsHardYes
        ? [t.hardYes, if (reason.isNotEmpty) reason].join(': ')
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (line != null)
          Padding(
            padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
            child: Text(
              line,
              key: const ValueKey('look-decision-line'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: StudioTextStyles.caption.copyWith(
                color: StudioColors.jarzGold,
              ),
            ),
          ),
        Row(
          children: [
            if (canFix)
              Expanded(
                child: OutlinedButton.icon(
                  key: const ValueKey('look-send-back'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white38,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  onPressed: off ? null : () => onSendBack(d),
                  icon: const Icon(Icons.undo),
                  label: Text(t.sendBack),
                ),
              ),
            if (canFix && canApprove) const SizedBox(width: StudioSpacing.sm),
            if (canApprove)
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('look-approve'),
                  style: FilledButton.styleFrom(
                    disabledBackgroundColor: const Color(0xFF3A3A3A),
                    disabledForegroundColor: Colors.white38,
                  ),
                  onPressed: off || !allShown || problems.isNotEmpty
                      ? null
                      : () => onApprove(d),
                  icon: const Icon(Icons.check),
                  label: Text(t.approve),
                ),
              ),
          ],
        ),
      ],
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
