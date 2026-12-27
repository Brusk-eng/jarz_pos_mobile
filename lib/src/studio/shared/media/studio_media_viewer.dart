import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import 'media_strings.dart';
import 'studio_network_image.dart';
import 'studio_pager.dart';
import 'studio_video_player.dart';
import 'studio_video_pool.dart';
import '../share/studio_share.dart';
import '../studio_toast.dart';

/// Opens a link outside the app (the browser or the system downloader).
/// Returns false when it could not. Tests replace it.
typedef StudioLinkOpener = Future<bool> Function(Uri url);

final studioLinkOpenerProvider = Provider<StudioLinkOpener>(
  (ref) =>
      (url) => launchUrl(url, mode: LaunchMode.externalApplication),
);

/// Where the viewer lives in the router. A real route (not a bare
/// `Navigator.push`) so the browser gets a history entry for it: browser back,
/// the iPhone home-screen app's back swipe and Android's back all close the
/// viewer first and leave the page under it alone.
const studioMediaViewerPath = '/media-viewer';

/// What the viewer route is opened with (router `extra`).
class StudioViewerArgs {
  const StudioViewerArgs(this.items, this.initialIndex);
  final List<StudioMedia> items;
  final int initialIndex;
}

/// The viewer route; add it once, at the top level of the router. Opened
/// without its items (a reload on the viewer's address) it goes to Today.
GoRoute studioMediaViewerRoute() => GoRoute(
  path: studioMediaViewerPath,
  redirect: (_, state) => state.extra is StudioViewerArgs ? null : '/today',
  pageBuilder: (_, state) {
    final args = state.extra! as StudioViewerArgs;
    return CustomTransitionPage<void>(
      key: state.pageKey,
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 180),
      child: StudioMediaViewer(
        items: args.items,
        initialIndex: args.initialIndex.clamp(0, args.items.length - 1),
      ),
      transitionsBuilder: (_, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
    );
  },
);

/// Full-screen viewer: swipe between [items], pinch-zoom pictures, play videos
/// with scrub and sound, and a download button that asks the server for a
/// download link.
Future<void> openStudioMediaViewer(
  BuildContext context, {
  required List<StudioMedia> items,
  int initialIndex = 0,
}) {
  if (items.isEmpty) return Future.value();
  final index = initialIndex.clamp(0, items.length - 1);
  final router = GoRouter.maybeOf(context);
  // Inside the app's router the viewer is a route, so back closes it.
  if (router != null &&
      !router.configuration
          .findMatch(Uri.parse(studioMediaViewerPath))
          .isError) {
    return router.push<void>(
      studioMediaViewerPath,
      extra: StudioViewerArgs(items, index),
    );
  }
  return Navigator.of(context, rootNavigator: true).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) =>
          StudioMediaViewer(items: items, initialIndex: index),
      transitionsBuilder: (_, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
    ),
  );
}

class StudioMediaViewer extends ConsumerStatefulWidget {
  const StudioMediaViewer({
    super.key,
    required this.items,
    this.initialIndex = 0,
    this.counter,
    this.onIndexChanged,
    this.footer,
  });

  /// May grow while open, but only after the item on screen.
  final List<StudioMedia> items;
  final int initialIndex;

  /// Replaces the "2 of 4" text of the top bar.
  final String? counter;
  final ValueChanged<int>? onIndexChanged;

  /// A bar under the media; it gets the way to move to another item.
  final Widget Function(BuildContext context, ValueChanged<int> goTo)? footer;

  @override
  ConsumerState<StudioMediaViewer> createState() => _StudioMediaViewerState();
}

class _StudioMediaViewerState extends ConsumerState<StudioMediaViewer> {
  late final PageController _pc = PageController(
    initialPage: widget.initialIndex,
  );
  StudioVideoPool? _pool;
  late int _index = widget.initialIndex;
  bool _zoomed = false;
  bool _downloading = false;

  /// Kept from one video to the next.
  bool _muted = false;

  /// A neighbour slides in; anything further is opened directly, so the videos
  /// in between do not start on the way.
  void _goTo(int i) {
    if (i == _index || !_pc.hasClients) return;
    if ((i - _index).abs() == 1) {
      studioPagerGo(_pc, i);
    } else {
      _pc.jumpToPage(i);
    }
  }

  @override
  void dispose() {
    _pc.dispose();
    _pool?.dispose();
    super.dispose();
  }

  StudioVideoPool get pool => _pool ??= StudioVideoPool(
    factory: ref.read(studioVideoControllerFactoryProvider),
  );

  Future<void> _download() async {
    final t = MediaStrings.of(context);
    final media = widget.items[_index];
    setState(() => _downloading = true);
    try {
      final ok = await saveStudioFile(ref, media);
      if (!ok) throw StateError('could not open');
    } catch (_) {
      showStudioToast(t.downloadFailed);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = MediaStrings.of(context);
    final n = widget.items.length;
    return Scaffold(
      backgroundColor: Colors.black,
      // A sheet with a text field over the viewer must not squeeze it.
      resizeToAvoidBottomInset: false,
      body: StudioVideoPoolScope(
        pool: pool,
        child: StudioPagerNav(
          autofocus: true,
          count: n,
          index: _index,
          onGo: (i) => studioPagerGo(_pc, i),
          onKey: (e) {
            if (e is KeyDownEvent &&
                e.logicalKey == LogicalKeyboardKey.escape) {
              Navigator.of(context).maybePop();
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: _withFooter(
            context,
            Stack(
              children: [
                PageView.builder(
                  key: const ValueKey('viewer-pages'),
                  controller: _pc,
                  itemCount: n,
                  physics: _zoomed
                      ? const NeverScrollableScrollPhysics()
                      : const PageScrollPhysics(),
                  onPageChanged: (i) {
                    setState(() {
                      _index = i;
                      _zoomed = false;
                    });
                    widget.onIndexChanged?.call(i);
                  },
                  itemBuilder: (_, i) {
                    final m = widget.items[i];
                    if (m.kind == MediaKind.video) {
                      return Padding(
                        padding: const EdgeInsets.only(top: 56),
                        child: StudioVideoPlayer(
                          media: m,
                          active: i == _index,
                          prefetch: (i - _index).abs() == 1,
                          autoplay: true,
                          muted: _muted,
                          onMutedChanged: (m) => setState(() => _muted = m),
                        ),
                      );
                    }
                    return _ZoomableImage(
                      media: m,
                      onZoomChanged: (z) {
                        if (i == _index && z != _zoomed) {
                          setState(() => _zoomed = z);
                        }
                      },
                    );
                  },
                ),
                PositionedDirectional(
                  start: 0,
                  end: 0,
                  top: 0,
                  child: SafeArea(
                    bottom: false,
                    child: Container(
                      height: 56,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      color: const Color(0x80000000),
                      child: Row(
                        children: [
                          IconButton(
                            key: const ValueKey('viewer-close'),
                            tooltip: t.close,
                            color: Colors.white,
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          Expanded(
                            child: Text(
                              widget.counter ??
                                  (n > 1 ? t.itemOf(_index + 1, n) : ''),
                              key: const ValueKey('viewer-counter'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                          StudioShareButton(
                            key: ValueKey(
                              'viewer-share-${widget.items[_index].id}',
                            ),
                            compact: true,
                            items: [ShareItem(widget.items[_index])],
                          ),
                          _downloading
                              ? const Padding(
                                  padding: EdgeInsets.all(14),
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  ),
                                )
                              : IconButton(
                                  key: const ValueKey('viewer-download'),
                                  tooltip: t.download,
                                  color: Colors.white,
                                  icon: const Icon(Icons.download),
                                  onPressed: _download,
                                ),
                        ],
                      ),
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

  Widget _withFooter(BuildContext context, Widget media) {
    final footer = widget.footer;
    if (footer == null) return media;
    return Column(
      children: [
        Expanded(child: media),
        footer(context, _goTo),
      ],
    );
  }
}

class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({required this.media, required this.onZoomChanged});

  final StudioMedia media;
  final ValueChanged<bool> onZoomChanged;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage> {
  final TransformationController _tc = TransformationController();
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _tc.addListener(() {
      final z = _tc.value.getMaxScaleOnAxis() > 1.02;
      if (z != _zoomed) {
        setState(() => _zoomed = z);
        widget.onZoomChanged(z);
      }
    });
  }

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  void _doubleTap(Offset at) {
    if (_tc.value.getMaxScaleOnAxis() > 1.02) {
      _tc.value = Matrix4.identity();
    } else {
      const s = 2.5;
      _tc.value = Matrix4.identity()
        ..translateByDouble(-at.dx * (s - 1), -at.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    Offset last = Offset.zero;
    final m = widget.media;
    return GestureDetector(
      onDoubleTapDown: (d) => last = d.localPosition,
      onDoubleTap: () => _doubleTap(last),
      child: InteractiveViewer(
        key: const ValueKey('viewer-zoom'),
        transformationController: _tc,
        // Panning only once zoomed in: at 1x a sideways drag belongs to the
        // page swipe.
        panEnabled: _zoomed,
        minScale: 1,
        maxScale: 5,
        child: Padding(
          padding: const EdgeInsets.only(top: 56),
          child: StudioNetworkImage(
            url: m.url,
            fit: BoxFit.contain,
            showErrorLabel: true,
            errorIcon: Icons.broken_image_outlined,
            // Full screen and zoomable: sharper than a tile, still not the
            // 4K original (decoded, that is 33 MB or more per picture).
            maxDecodePx: 2048,
          ),
        ),
      ),
    );
  }
}
