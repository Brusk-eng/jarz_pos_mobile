import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/studio_screen.dart';
import '../../../../core/theme/studio_tokens.dart';
import '../../data/assistant_models.dart';
import '../../state/assistant_notifier.dart';
import '../assistant_strings.dart';
import 'assistant_mode_sheet.dart';

/// Where a confirmed record opens in the Studio, or null when it has no
/// screen of its own (a single shot note).
String? studioAssistantResultRoute(
  StudioAssistantResult r,
  Map<String, dynamic>? draft,
) {
  final name = r.resultName;
  switch (r.resultDoctype) {
    case 'Studio Piece':
      return name == null ? null : StudioRoutes.piece(name);
    case 'Studio Version':
      // A comment: its piece is the screen.
      final piece = draft?['piece_id']?.toString() ?? '';
      return piece.isNotEmpty ? StudioRoutes.piece(piece) : null;
    // Shoots and My ideas are parked: no link to them.
    case 'Studio Shoot':
      return null;
    case 'Studio Decision':
      return name == null ? null : '/inbox/decisions/$name';
    case 'Studio Idea':
      return null;
    case 'Studio Task':
      return StudioRoutes.today;
    case 'Studio Reference':
      return name == null ? null : '${StudioRoutes.references}/$name';
  }
  return null;
}

/// What the person sent: typed text, the voice transcript, photo thumbnails.
class AssistantUserBubble extends StatelessWidget {
  const AssistantUserBubble({
    super.key,
    this.text,
    this.transcript,
    this.thumbs = const [],
    this.imageCount = 0,
  });

  final String? text;
  final String? transcript;
  final List<Uint8List> thumbs;
  final int imageCount;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final theme = Theme.of(context);
    final hasText = (text ?? '').isNotEmpty;
    final hasVoice = (transcript ?? '').isNotEmpty;
    if (!hasText && !hasVoice && thumbs.isEmpty && imageCount == 0) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.85,
        ),
        child: Container(
          key: const ValueKey('user-bubble'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: StudioColors.softBlush.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(StudioRadii.md),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (thumbs.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in thumbs)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 56,
                            height: 56,
                            child: Image.memory(
                              t,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const ColoredBox(color: StudioColors.border),
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              else if (imageCount > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.photo_camera_outlined, size: 16),
                      const SizedBox(width: 4),
                      Text(s.studioAssistantPhotoCount(imageCount)),
                    ],
                  ),
                ),
              if (hasText) Text(text!, style: theme.textTheme.bodyMedium),
              if (hasVoice)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.mic, size: 16),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        transcript!,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A question's answer, a briefing, or the "not supported" line.
class AssistantAnswerView extends StatelessWidget {
  const AssistantAnswerView({super.key, required this.result});
  final StudioAssistantResult result;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final theme = Theme.of(context);
    final isBrief = result.kind == StudioAssistantKind.briefing;
    final text = (result.say ?? result.answer ?? '').trim();
    return Card(
      key: ValueKey('answer-${result.request}'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(StudioSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  studioAssistantKindIcon(result.kind),
                  size: 20,
                  color: StudioColors.deepPlum,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.kindLabel(result.kind ?? ''),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            if (isBrief && result.sections.isNotEmpty)
              for (final sec in result.sections) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 2),
                  child: Text(
                    sec.title,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: StudioColors.deepPlum,
                    ),
                  ),
                ),
                if (sec.rows.isEmpty)
                  Text(
                    s.studioAssistantNothingToday,
                    style: theme.textTheme.bodySmall,
                  ),
                for (final r in sec.rows) _Row(label: r.label, value: r.value),
              ]
            else ...[
              if (text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SelectableText(text),
                ),
              if (result.rows.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    children: [
                      for (final r in result.rows)
                        _Row(
                          label: r.label,
                          value: r.value,
                          header: r.value.isEmpty,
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

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, this.header = false});
  final String label;
  final String value;
  final bool header;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: header
                  ? theme.textTheme.labelLarge
                  : theme.textTheme.bodyMedium,
            ),
          ),
          if (value.isNotEmpty) ...[
            const SizedBox(width: 8),
            // A long value wraps (never overflows a 360 px row, also RTL).
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.end,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: StudioColors.plumMuted,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The compact line of a saved card, with "Open" when the record has a screen.
class AssistantDoneTile extends StatelessWidget {
  const AssistantDoneTile({super.key, required this.card, this.onNew});
  final AssistantCard card;

  /// Shown on the last saved card: starts a new conversation.
  final VoidCallback? onNew;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final route = studioAssistantResultRoute(card.result, card.draft);
    final summary = _summary(card);
    return Container(
      key: ValueKey('done-${card.request}'),
      padding: const EdgeInsets.all(StudioSpacing.md),
      decoration: BoxDecoration(
        color: StudioColors.success.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(StudioRadii.md),
        border: Border.all(color: StudioColors.success.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.check_circle, color: StudioColors.success),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              [
                s.kindLabel(card.kind),
                s.studioAssistantDone,
                if (summary.isNotEmpty) summary,
              ].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (route != null)
            TextButton(
              key: const ValueKey('done-open'),
              onPressed: () => context.push(route),
              child: Text(s.studioAssistantOpen),
            ),
          if (onNew != null)
            TextButton(
              key: const ValueKey('done-new'),
              onPressed: onNew,
              child: Text(s.studioAssistantNewRequest),
            ),
        ],
      ),
    );
  }

  static String _summary(AssistantCard c) {
    final d = c.draft ?? const <String, dynamic>{};
    String t(String k) => d[k]?.toString() ?? '';
    switch (c.kind) {
      case StudioAssistantKind.task:
        final tasks = d['tasks'];
        if (tasks is List && tasks.isNotEmpty) {
          final first = tasks.first is Map ? (tasks.first as Map)['text'] : '';
          return tasks.length == 1 ? '$first' : '$first +${tasks.length - 1}';
        }
        return '';
      case StudioAssistantKind.taskDone:
        return t('task_text');
      case StudioAssistantKind.shotNote:
        return t('note');
      case StudioAssistantKind.comment:
        return t('piece_title');
      default:
        return t('title');
    }
  }
}

/// A card that failed with no draft to retry, or was thrown away.
class AssistantStatusLine extends StatelessWidget {
  const AssistantStatusLine({
    super.key,
    required this.text,
    this.icon = Icons.info_outline,
    this.color,
  });
  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(icon, size: 16, color: color ?? StudioColors.plumMuted),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: color ?? StudioColors.plumMuted,
            ),
          ),
        ),
      ],
    ),
  );
}
