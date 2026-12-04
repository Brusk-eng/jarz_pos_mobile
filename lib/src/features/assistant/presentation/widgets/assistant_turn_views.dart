import 'dart:typed_data' show Uint8List;

import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import '../../state/assistant_notifier.dart';
import 'assistant_answer_view.dart';
import 'assistant_kind_ui.dart';

/// The user's side of a turn: a bubble at the end edge (right in English, left
/// in Arabic) with the typed text, the voice transcript and the photos.
class AssistantUserBubble extends StatelessWidget {
  const AssistantUserBubble({
    super.key,
    this.text,
    this.transcript,
    this.voice = false,
    this.images = const [],
    this.imageCount = 0,
  });

  final String? text;

  /// What a voice note said (shown with a mic icon).
  final String? transcript;

  /// A voice note whose transcript has not arrived yet.
  final bool voice;
  final List<Uint8List> images;

  /// Photos known only by count (turns loaded from the history).
  final int imageCount;

  bool get hasContent =>
      (text ?? '').isNotEmpty ||
      (transcript ?? '').isNotEmpty ||
      voice ||
      images.isNotEmpty ||
      imageCount > 0;

  @override
  Widget build(BuildContext context) {
    if (!hasContent) return const SizedBox.shrink();
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onPrimaryContainer,
    );
    final spoken = (transcript ?? '').isNotEmpty ? transcript! : null;
    final typed = (text ?? '').isNotEmpty ? text! : null;
    final count = images.isNotEmpty ? images.length : imageCount;
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.82,
        ),
        child: Container(
          margin: const EdgeInsets.only(top: 8, bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: const BorderRadiusDirectional.only(
              topStart: Radius.circular(18),
              topEnd: Radius.circular(18),
              bottomStart: Radius.circular(18),
              bottomEnd: Radius.circular(4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (images.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Wrap(
                    key: const ValueKey('bubble-photos'),
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final bytes in images)
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.memory(
                            bytes,
                            width: 72,
                            height: 72,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          ),
                        ),
                    ],
                  ),
                )
              else if (count > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    l10n.assistantPhotoCount(count),
                    key: const ValueKey('bubble-photo-count'),
                    style: style,
                  ),
                ),
              if (typed != null) SelectableText(typed, style: style),
              if (spoken != null || (voice && typed == null))
                Padding(
                  padding: EdgeInsets.only(top: typed != null ? 4 : 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.mic,
                        size: 16,
                        color: scheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          spoken ?? l10n.assistantVoiceNote,
                          style: style,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A turn of the conversation that is over: rendered read-only and compact.
class AssistantPastTurnView extends StatelessWidget {
  const AssistantPastTurnView({
    super.key,
    required this.turn,
    required this.onReopen,
  });

  final AssistantTurn turn;

  /// Null when the screen is busy (the Open button is disabled).
  final VoidCallback? onReopen;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final result = turn.result;
    switch (turn.status) {
      case AssistantTurnStatus.answered:
        return AssistantAnswerView(result: result);
      case AssistantTurnStatus.confirmed:
        return AssistantDoneTile(
          result:
              turn.confirmResult ??
              AssistantConfirmResult(
                ok: true,
                request: result.request,
                kind: result.kind,
              ),
          compact: true,
        );
      case AssistantTurnStatus.failed:
        return AssistantFailedLine(result: result);
      case AssistantTurnStatus.discarded:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(Icons.block, size: 16, color: theme.colorScheme.outline),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${l10n.assistantTurnDiscarded} · '
                  '${assistantKindLabel(l10n, result.kind)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.outline,
                  ),
                ),
              ),
            ],
          ),
        );
      case AssistantTurnStatus.open:
        return Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 6, 4),
            child: Row(
              children: [
                Icon(
                  assistantKindIcon(result.kind),
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(assistantKindLabel(l10n, result.kind)),
                      Text(
                        l10n.assistantTurnUnfinished,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: kAssistantTurnWarn,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  key: ValueKey('reopen-${result.request}'),
                  onPressed: onReopen,
                  child: Text(l10n.assistantTurnOpen),
                ),
              ],
            ),
          ),
        );
    }
  }
}

/// A request that failed with nothing to edit: its error, else a generic line.
class AssistantFailedLine extends StatelessWidget {
  const AssistantFailedLine({super.key, required this.result});

  final AssistantInterpretResult result;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final detail = (result.error ?? '').isNotEmpty
        ? result.error!
        : ((result.answer ?? '').isNotEmpty
              ? result.answer!
              : context.l10n.assistantRequestFailedGeneric);
    return Container(
      key: const ValueKey('failed-line'),
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: scheme.onErrorContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              detail,
              style: TextStyle(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

const kAssistantTurnWarn = Color(0xFFB45309);

/// "Done": the posted document. [compact] is the history line; otherwise the
/// live tile, with an optional "New request" button.
class AssistantDoneTile extends StatelessWidget {
  const AssistantDoneTile({
    super.key,
    required this.result,
    this.onNew,
    this.showNew = false,
    this.compact = false,
  });

  final AssistantConfirmResult result;
  final VoidCallback? onNew;
  final bool showNew;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final doc = [
      if (result.resultDoctype != null) result.resultDoctype!,
      if (result.resultName != null) result.resultName!,
    ].join(' ');
    final green = Colors.green.shade600;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: EdgeInsets.all(compact ? 10 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle, color: green, size: compact ? 22 : 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.assistantDoneTitle,
                        style: compact
                            ? theme.textTheme.titleSmall
                            : theme.textTheme.titleMedium,
                      ),
                      if (doc.isNotEmpty)
                        SelectableText(
                          doc,
                          textDirection: TextDirection.ltr,
                          style: theme.textTheme.bodyMedium,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (result.message != null && !compact) ...[
              const SizedBox(height: 6),
              Text(result.message!),
            ],
            if (result.itemResults.isNotEmpty && !compact) ...[
              const SizedBox(height: 4),
              for (final item in result.itemResults)
                ListTile(
                  key: ValueKey('item-result-${item.name}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    item.ok ? Icons.check_circle : Icons.error_outline,
                    color: item.ok ? green : theme.colorScheme.error,
                  ),
                  title: Text(item.label ?? item.name),
                  subtitle: Text(
                    item.ok
                        ? l10n.assistantApprovalItemDone
                        : [
                            l10n.assistantApprovalItemFailed,
                            if (item.message != null) item.message!,
                          ].join(' · '),
                  ),
                ),
            ],
            if (result.alreadyConfirmed && !compact) ...[
              const SizedBox(height: 6),
              Text(
                l10n.assistantAlreadyConfirmed,
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (showNew && onNew != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonalIcon(
                  onPressed: onNew,
                  icon: const Icon(Icons.add_comment_outlined),
                  label: Text(l10n.assistantNewRequest),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
