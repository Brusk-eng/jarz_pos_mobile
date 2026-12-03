import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';

/// Undo of an earlier request: what will happen is shown first and
/// prominently; the reason (when the target needs one) is typed below.
class UndoDraftCard extends StatelessWidget {
  const UndoDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final UndoDraft draft;
  final ValueChanged<UndoDraft> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final target = [
      if (draft.label != null) draft.label!,
      if (draft.resultName != null) draft.resultName!,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.undo,
          title: l10n.assistantUndoTitle,
        ),
        if (draft.original != null || target.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              target.isNotEmpty
                  ? target
                  : l10n.assistantUndoOriginal(draft.original!),
              key: const ValueKey('undo-target'),
              style: theme.textTheme.bodyMedium,
            ),
          ),
        Container(
          key: const ValueKey('undo-effect'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.assistantUndoWhatHappens,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                draft.effect ?? '',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: scheme.onErrorContainer,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('undo-reason'),
          label: draft.needsReason
              ? '${l10n.assistantUndoReasonLabel} *'
              : l10n.assistantUndoReasonLabel,
          value: draft.reason,
          maxLines: 2,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(reason: v)),
        ),
      ],
    );
  }
}
