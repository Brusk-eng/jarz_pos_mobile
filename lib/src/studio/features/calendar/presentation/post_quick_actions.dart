import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/frame/studio_frame.dart';
import '../../../core/network/studio_api.dart';
import '../../../core/theme/studio_tokens.dart';
import '../../../data/models/studio_models.dart';
import '../../../shared/bidi_text.dart';
import '../../../shared/layout/studio_layout.dart';
import '../../../shared/media/studio_media_widgets.dart';
import '../../../shared/person_text.dart';
import '../../../shared/share/studio_share.dart';
import '../../../shared/studio_tr.dart';
import '../../pieces/presentation/piece_widgets.dart';
import '../../plan/post_panel_parts.dart';
import '../calendar_strings.dart';
import '../data/calendar_repository.dart';

/// Everything a poster does with a post, in one row, with no page inside a
/// page: share the Arabic files in one press, the English in one press, or
/// both together as one carousel; then "I posted it" or "Won't post".
///
/// It sits at the top of the post (pinned above the details) and in the quick
/// sheet a calendar tile opens, so none of it needs the piece or the version.
class PostQuickActions extends ConsumerStatefulWidget {
  const PostQuickActions({
    super.key,
    required this.post,
    this.onGone,
    this.onDone,
  });

  final SocialPost post;

  /// The post no longer exists. Null: a toast only.
  final VoidCallback? onGone;

  /// After "I posted it" or "Won't post" went through (the quick sheet closes).
  final VoidCallback? onDone;

  @override
  ConsumerState<PostQuickActions> createState() => _PostQuickActionsState();
}

class _PostQuickActionsState extends ConsumerState<PostQuickActions> {
  bool _busy = false;

  PostNotifier get _notifier => ref.read(postProvider(widget.post.id).notifier);

  Future<bool> _run(Future<void> Function() op, {required String done}) async {
    final c = CalendarStrings.of(context);
    setState(() => _busy = true);
    try {
      await op();
      if (mounted) showSnack(context, done);
      return true;
    } on StudioGateFailed catch (e) {
      if (mounted) {
        await showGateProblemsSheet(
          context,
          problems: e.problems,
          message: e.message,
        );
      }
    } on StudioNotFound {
      if (mounted) {
        showSnack(context, c.gone);
        widget.onGone?.call();
      }
    } on StudioNotPermitted catch (e) {
      if (mounted) showSnack(context, c.error(e));
      await _notifier.refresh();
    } catch (e) {
      if (mounted) showSnack(context, c.error(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return false;
  }

  Future<void> _markPosted() async {
    final c = CalendarStrings.of(context);
    final link = await askText(
      context,
      title: c.markPostedTitle,
      label: c.linkLabel,
      required: false,
    );
    if (link == null) return;
    final ok = await _run(
      () => _notifier.markPosted(
        link: link.isEmpty ? null : link,
        requestId: const Uuid().v4(),
      ),
      done: c.markedPosted,
    );
    if (ok) widget.onDone?.call();
  }

  Future<void> _wontPost() async {
    final c = CalendarStrings.of(context);
    final reason = await askText(
      context,
      title: c.wontPostTitle,
      label: c.reasonLabel,
      requiredMessage: c.reasonNeeded,
    );
    if (reason == null) return;
    final ok = await _run(
      () => _notifier.wontPost(reason, requestId: const Uuid().v4()),
      done: c.markedWont,
    );
    if (ok) widget.onDone?.call();
  }

  Future<void> _retry() async {
    final c = CalendarStrings.of(context);
    await _run(
      () => _notifier.retry(requestId: const Uuid().v4()),
      done: c.retrying,
    );
  }

  Future<void> _sendTikTokNow() async {
    final c = CalendarStrings.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('send-tiktok-dialog'),
        title: Text(c.sendTikTokTitle),
        actions: [
          TextButton(
            key: const ValueKey('send-tiktok-cancel'),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(c.cancel),
          ),
          FilledButton(
            key: const ValueKey('send-tiktok-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(c.sendTikTokConfirm),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _run(
      () => _notifier.sendTikTokNow(requestId: const Uuid().v4()),
      done: c.sentToTikTok,
    );
  }

  List<Widget> _shareButtons(BuildContext context) {
    final post = widget.post;
    final panes = [
      for (final p in watchPostPanes(ref, post))
        if (p.files.isNotEmpty) p,
    ];
    if (panes.isEmpty) return const [];
    final caps = postCaptions(post);
    final whole = withoutBidiIsolates(postWholeCaption(post) ?? '');
    String cap(String? part) =>
        part == null || part.trim().isEmpty ? whole : withoutBidiIsolates(part);
    List<ShareItem> items(List<StudioMedia> files) => [
      for (final m in files) ShareItem(m),
    ];

    if (panes.length == 1) {
      return [
        StudioShareButton(
          buttonKey: const ValueKey('quick-share-all'),
          items: items(panes.first.files),
          caption: whole,
          label: panes.first.files.length > 1
              ? context.tr(
                  'Share all ${panes.first.files.length}',
                  'شارك الـ ${panes.first.files.length} كلهم',
                )
              : null,
        ),
      ];
    }

    final ar = panes.where((p) => p.lang == 'ar').firstOrNull;
    final en = panes.where((p) => p.lang == 'en').firstOrNull;
    // Both in one post: every Arabic slide, then every English one, each file
    // once (a file with no language sits in both panes).
    final seen = <String>{};
    final both = [
      for (final p in [?ar, ?en])
        for (final m in p.files)
          if (seen.add(m.id)) m,
    ];
    return [
      if (ar != null)
        StudioShareButton(
          buttonKey: const ValueKey('quick-share-ar'),
          items: items(ar.files),
          caption: cap(caps.ar),
          label: context.tr('Share Arabic', 'شارك العربي'),
        ),
      if (en != null)
        StudioShareButton(
          buttonKey: const ValueKey('quick-share-en'),
          items: items(en.files),
          caption: cap(caps.en),
          label: context.tr('Share English', 'شارك الإنجليزي'),
        ),
      StudioShareButton(
        buttonKey: const ValueKey('quick-share-both'),
        items: items(both),
        caption: whole,
        outlined: true,
        label: context.tr(
          'Arabic + English in one post',
          'عربي + إنجليزي في بوست واحد',
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final c = CalendarStrings.of(context);
    final a = widget.post.actions;
    final share = _shareButtons(context);
    final status = <Widget>[
      if (a.contains('mark_posted'))
        FilledButton.icon(
          key: const ValueKey('mark-posted'),
          style: FilledButton.styleFrom(
            backgroundColor: Colors.green.shade700,
            foregroundColor: Colors.white,
          ),
          icon: const Icon(Icons.check_circle_outline),
          onPressed: _busy ? null : _markPosted,
          label: Text(c.actionMarkPosted),
        ),
      if (a.contains('retry'))
        FilledButton.icon(
          key: const ValueKey('retry'),
          icon: const Icon(Icons.refresh),
          onPressed: _busy ? null : _retry,
          label: Text(c.actionRetry),
        ),
      if (a.contains('send_tiktok_now'))
        FilledButton.icon(
          key: const ValueKey('send-tiktok-now'),
          icon: const Icon(Icons.send),
          onPressed: _busy ? null : _sendTikTokNow,
          label: Text(c.actionSendTikTokNow),
        ),
      if (a.contains('wont_post'))
        OutlinedButton.icon(
          key: const ValueKey('wont-post'),
          icon: const Icon(Icons.block),
          onPressed: _busy ? null : _wontPost,
          label: Text(c.actionWontPost),
        ),
    ];
    if (share.isEmpty && status.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('post-quick-bar'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: StudioSpacing.gutter,
        vertical: StudioSpacing.sm,
      ),
      decoration: const BoxDecoration(
        color: StudioColors.blushPale,
        border: Border(bottom: BorderSide(color: StudioColors.border)),
      ),
      child: Wrap(
        spacing: StudioSpacing.sm,
        runSpacing: StudioSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ...share,
          if (status.isNotEmpty)
            Wrap(
              key: const ValueKey('post-actions'),
              spacing: StudioSpacing.sm,
              runSpacing: StudioSpacing.sm,
              children: status,
            ),
        ],
      ),
    );
  }
}

/// Where a post opens: the panel beside the week (wide), its own page
/// (phone), or the old calendar page (old frame).
void openPost(BuildContext context, WidgetRef ref, String postId) {
  final frame = ref.read(studioFrameOnProvider);
  if (!frame) {
    context.push('/calendar/post/$postId');
  } else if (context.isWideScreen) {
    context.go('/plan/post/$postId');
  } else {
    context.push('/plan/post/$postId');
  }
}

/// The quick sheet a calendar tile opens: share and "posted / won't post"
/// right there, without opening the post.
Future<void> showPostQuickSheet(
  BuildContext context,
  WidgetRef ref,
  String postId,
) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Consumer(
        builder: (ctx, sheetRef, _) {
          final value = sheetRef.watch(postProvider(postId));
          final post = value.valueOrNull;
          if (post == null) {
            return Padding(
              padding: const EdgeInsets.all(StudioSpacing.xl),
              child: Center(
                child: value.hasError
                    ? Text(CalendarStrings.of(ctx).error(value.error!))
                    : const CircularProgressIndicator(),
              ),
            );
          }
          return Column(
            key: const ValueKey('post-quick-sheet'),
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: StudioSpacing.gutter,
                ),
                child: Row(
                  children: [
                    StudioThumb(
                      media: post.thumb,
                      width: 44,
                      height: 56,
                      radius: BorderRadius.circular(StudioRadii.sm),
                    ),
                    const SizedBox(width: StudioSpacing.md),
                    Expanded(
                      child: PersonText(
                        post.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: StudioSpacing.md),
              PostQuickActions(
                post: post,
                onGone: () => Navigator.of(sheet).pop(),
                onDone: () => Navigator.of(sheet).pop(),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsets.all(StudioSpacing.sm),
                  child: TextButton.icon(
                    key: const ValueKey('quick-open-post'),
                    icon: const Icon(Icons.open_in_new),
                    onPressed: () {
                      Navigator.of(sheet).pop();
                      openPost(context, ref, postId);
                    },
                    label: Text(ctx.tr('Open the post', 'افتح البوست')),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
