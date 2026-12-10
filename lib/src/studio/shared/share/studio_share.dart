import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/studio_api.dart';
import '../../core/theme/studio_tokens.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../../data/studio_file.dart';
import '../media/studio_media_viewer.dart' show studioLinkOpenerProvider;
import '../studio_toast.dart';
import '../studio_tr.dart';
import 'studio_share_platform.dart';

/// One file to share: its media and, for an EN/AR pair, its language.
class ShareItem {
  const ShareItem(this.media, {this.lang});

  final StudioMedia media;
  final StudioLang? lang;
}

/// The files of a version as share items (each keeps its language).
List<ShareItem> versionShareItems(PieceVersion v) => v.files.isNotEmpty
    ? [for (final f in v.files) ShareItem(f.media, lang: f.lang)]
    : [for (final f in v.frames) ?f.asset.media].map(ShareItem.new).toList();

/// Reads files through `share.file` (same origin) and keeps what it read for
/// the life of the owner, so a second tap needs no wait and, in Safari, runs
/// inside the tap.
class StudioFileCache {
  StudioFileCache(this._ref);

  final WidgetRef _ref;
  final Map<String, StudioFile> _files = {};
  final Map<String, Future<StudioFile>> _loading = {};

  StudioFile? peek(String mediaId) => _files[mediaId];

  bool hasAll(Iterable<StudioMedia> media) =>
      media.every((m) => _files.containsKey(m.id));

  Future<StudioFile> get(StudioMedia m) {
    final have = _files[m.id];
    if (have != null) return Future.value(have);
    return _loading[m.id] ??= _ref
        .read(studioApiProvider)
        .fileBytes(m.id)
        .then((f) => _files[m.id] = f)
        .whenComplete(() {
          // A block body: returning the removed future would make it wait on itself.
          _loading.remove(m.id);
        });
  }
}

/// Saves one file to the device. On the web it is a real file download of the
/// bytes (right name, nothing opened in a tab); on iOS Safari "Save Image" and
/// "Save Video" come through the share sheet. Where there is no such download
/// (the Android app) or the bytes could not be read, it opens the signed link
/// from `media.download_link`, as it always did. True when it started.
Future<bool> saveStudioFile(
  WidgetRef ref,
  StudioMedia m, {
  StudioFileCache? cache,
}) async {
  final platform = ref.read(studioSharePlatformProvider);
  if (platform.isWeb) {
    try {
      final file = cache != null
          ? await cache.get(m)
          : await ref.read(studioApiProvider).fileBytes(m.id);
      if (await platform.saveFile(file)) return true;
    } catch (_) {
      // Fall through to the signed link.
    }
  }
  try {
    final link = await ref
        .read(studioApiProvider)
        .mediaDownloadLink(mediaId: m.id);
    return await ref.read(studioLinkOpenerProvider)(Uri.parse(link.url));
  } catch (_) {
    return false;
  }
}

/// The Share button: one tap opens the device share sheet with the real
/// file(s) and puts the post caption on the clipboard.
///
/// On a browser where files cannot be shared (desktop) the same button saves
/// the files and copies the caption. On the web the image files are read when
/// the screen opens, so the tap itself has nothing to wait for; for a video or
/// a slow line the first tap shows "Preparing…" and, if the browser refuses
/// the late share, the button turns into "Share now" for a second tap.
class StudioShareButton extends ConsumerStatefulWidget {
  const StudioShareButton({
    super.key,
    required this.items,
    this.caption,
    this.compact = false,
  });

  final List<ShareItem> items;

  /// The post caption, copied in the same tap. Null or empty: nothing copied.
  final String? caption;

  /// An icon-only button (the full-screen viewer).
  final bool compact;

  @override
  ConsumerState<StudioShareButton> createState() => _StudioShareButtonState();
}

enum _Phase { idle, preparing, ready, sharing }

class _StudioShareButtonState extends ConsumerState<StudioShareButton> {
  late final StudioFileCache _cache = StudioFileCache(ref);
  _Phase _phase = _Phase.idle;
  List<StudioMedia> _pending = const [];

  bool get _hasCaption => (widget.caption ?? '').trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    // Web only: read the pictures now so the tap can share at once. Videos
    // are large; they wait for the tap.
    if (ref.read(studioSharePlatformProvider).isWeb) {
      for (final i in widget.items) {
        if (i.media.kind == MediaKind.image) {
          _cache.get(i.media).then((_) {}, onError: (Object _) {});
        }
      }
    }
  }

  Future<StudioLang?> _askLanguage() {
    return showModalBottomSheet<StudioLang>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(StudioSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                ctx.tr('Which language?', 'أنهي لغة؟'),
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
              const SizedBox(height: StudioSpacing.md),
              FilledButton(
                key: const ValueKey('share-lang-en'),
                onPressed: () => Navigator.of(ctx).pop(StudioLang.en),
                child: const Text('English'),
              ),
              const SizedBox(height: StudioSpacing.sm),
              FilledButton(
                key: const ValueKey('share-lang-ar'),
                onPressed: () => Navigator.of(ctx).pop(StudioLang.ar),
                child: const Text('العربية'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onTap() async {
    if (_phase == _Phase.preparing || _phase == _Phase.sharing) return;
    final platform = ref.read(studioSharePlatformProvider);
    // 1. Which files: a pair asks which language, anything else is all of it.
    var media = [for (final i in widget.items) i.media];
    final langs = {for (final i in widget.items) ?i.lang};
    if (_phase == _Phase.ready && _pending.isNotEmpty) {
      media = _pending;
    } else if (langs.length > 1) {
      final pick = await _askLanguage();
      if (pick == null || !mounted) return;
      media = [
        for (final i in widget.items)
          if (i.lang == null || i.lang == pick) i.media,
      ];
    }
    if (media.isEmpty) return;
    final hasVideo = media.any((m) => m.kind == MediaKind.video);
    final caption = widget.caption;

    // 2. A browser that cannot share files: save them and copy the caption.
    if (!platform.supportsFileShare(video: hasVideo)) {
      if (_hasCaption) await platform.copyText(caption!);
      await _saveInstead(media);
      return;
    }

    // 3. Files already here: share inside this very tap.
    if (_cache.hasAll(media)) {
      await _doShare(media);
      return;
    }

    // 4. Read them, then try; a browser that refuses the late call gets a
    // second tap.
    setState(() {
      _phase = _Phase.preparing;
      _pending = media;
    });
    try {
      await Future.wait([for (final m in media) _cache.get(m)]);
    } catch (_) {
      if (!mounted) return;
      setState(() => _phase = _Phase.idle);
      showStudioToast(
        context.tr(
          'Could not get the file. Try again.',
          'ماقدرتش أجيب الملف. جرّب تاني.',
        ),
      );
      return;
    }
    if (!mounted) return;
    await _doShare(media, late: true);
  }

  Future<void> _doShare(List<StudioMedia> media, {bool late = false}) async {
    final platform = ref.read(studioSharePlatformProvider);
    final files = [for (final m in media) _cache.peek(m.id)!];
    final done = context.tr(
      'Caption copied. Paste it in Instagram or TikTok.',
      'الكابشن اتنسخ. الصقه في إنستجرام أو تيك توك.',
    );
    final failed = context.tr(
      'Could not share. Try again.',
      'ماقدرتش أشارك. جرّب تاني.',
    );
    final again = context.tr('Ready. Tap Share now.', 'جاهز. دوس شارك دلوقتي.');
    if (!late && mounted) setState(() => _phase = _Phase.sharing);
    final result = await platform.share(files, caption: widget.caption);
    if (!mounted) return;
    switch (result) {
      case StudioShareResult.needsTap:
        setState(() {
          _phase = _Phase.ready;
          _pending = media;
        });
        showStudioToast(again);
      case StudioShareResult.unsupported:
        if (_hasCaption) await platform.copyText(widget.caption!);
        await _saveInstead(media);
      case StudioShareResult.failed:
        setState(() => _phase = _Phase.idle);
        showStudioToast(failed);
      case StudioShareResult.shared || StudioShareResult.cancelled:
        setState(() {
          _phase = _Phase.idle;
          _pending = const [];
        });
        if (_hasCaption) showStudioToast(done);
    }
  }

  Future<void> _saveInstead(List<StudioMedia> media) async {
    final saved = context.tr(
      _hasCaption
          ? 'Files saved. Caption copied: paste it where you post.'
          : 'Files saved.',
      _hasCaption
          ? 'الملفات اتحفظت والكابشن اتنسخ. الصقه مكان ما بتنشر.'
          : 'الملفات اتحفظت.',
    );
    final failed = context.tr(
      'Could not save. Try again.',
      'ماقدرتش أحفظ. جرّب تاني.',
    );
    setState(() => _phase = _Phase.preparing);
    var ok = true;
    for (final m in media) {
      ok = await saveStudioFile(ref, m, cache: _cache) && ok;
    }
    if (!mounted) return;
    setState(() {
      _phase = _Phase.idle;
      _pending = const [];
    });
    showStudioToast(ok ? saved : failed);
  }

  @override
  Widget build(BuildContext context) {
    final platform = ref.read(studioSharePlatformProvider);
    final hasVideo = widget.items.any((i) => i.media.kind == MediaKind.video);
    final canShare = platform.supportsFileShare(video: hasVideo);
    final busy = _phase == _Phase.preparing || _phase == _Phase.sharing;
    final label = switch (_phase) {
      _Phase.preparing => context.tr('Preparing…', 'بجهّز…'),
      _Phase.ready => context.tr('Share now', 'شارك دلوقتي'),
      _ =>
        canShare
            ? context.tr('Share', 'شارك')
            : context.tr('Download and copy caption', 'نزّل وانسخ الكابشن'),
    };
    final icon = busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(canShare ? Icons.ios_share : Icons.download);
    if (widget.compact) {
      return IconButton(
        key: const ValueKey('share-button'),
        tooltip: label,
        color: Colors.white,
        icon: icon,
        onPressed: busy ? null : _onTap,
      );
    }
    return FilledButton.icon(
      key: const ValueKey('share-button'),
      icon: icon,
      onPressed: busy ? null : _onTap,
      label: Text(label),
    );
  }
}
