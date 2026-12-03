import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';

/// The assistant's one question about a card (a missing or ambiguous field)
/// with a big mic to answer it by voice. The reply replaces that card.
class AssistantAskBackBox extends StatelessWidget {
  const AssistantAskBackBox({
    super.key,
    required this.question,
    required this.recording,
    required this.enabled,
    required this.onTap,
  });

  final String question;

  /// This card's reply is being recorded.
  final bool recording;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.help_outline, color: scheme.onSecondaryContainer),
              const SizedBox(width: 8),
              Text(
                l10n.assistantAskBackTitle,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSecondaryContainer,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SelectableText(
            question,
            key: const ValueKey('ask-back-question'),
            style: theme.textTheme.titleMedium?.copyWith(
              color: scheme.onSecondaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const ValueKey('ask-back-mic'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: recording ? Colors.red.shade600 : null,
            ),
            onPressed: enabled ? onTap : null,
            icon: Icon(recording ? Icons.stop_rounded : Icons.mic, size: 28),
            label: Text(
              recording
                  ? l10n.assistantEditByVoiceStop
                  : l10n.assistantAskBackAnswer,
              style: theme.textTheme.titleMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Edit by voice": records a spoken change to a draft and sends it with the
/// request it edits.
class AssistantEditByVoiceButton extends StatelessWidget {
  const AssistantEditByVoiceButton({
    super.key,
    required this.recording,
    required this.enabled,
    required this.onTap,
  });

  final bool recording;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return OutlinedButton.icon(
      onPressed: enabled ? onTap : null,
      style: recording
          ? OutlinedButton.styleFrom(foregroundColor: Colors.red.shade600)
          : null,
      icon: Icon(recording ? Icons.stop_rounded : Icons.mic_none),
      label: Text(
        recording ? l10n.assistantEditByVoiceStop : l10n.assistantEditByVoice,
      ),
    );
  }
}
