import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_ref_picker.dart';

/// Editable task / reminder for the task board.
class TaskDraftCard extends StatelessWidget {
  const TaskDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final TaskDraft draft;
  final ValueChanged<TaskDraft> onChanged;
  final bool enabled;

  Future<void> _pickAssignee(BuildContext context) async {
    final hit = await showAssistantRefPicker(
      context,
      kind: AssistantRefKind.user,
      title: context.l10n.assistantPickAssignee,
      initialQuery: draft.assignedTo == null ? draft.assignedText : null,
    );
    if (hit == null) return;
    onChanged(draft.withAssignee(hit.value, hit.label));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final priorities = <AssistantOption>[
      AssistantOption(value: 'Normal', label: l10n.tasksPriorityNormal),
      AssistantOption(value: 'High', label: l10n.tasksPriorityHigh),
      AssistantOption(value: 'Urgent', label: l10n.tasksPriorityUrgent),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.task_alt_outlined,
          title: l10n.assistantTaskTitle,
        ),
        AssistantTextField(
          key: const ValueKey('task-title'),
          label: l10n.assistantTaskTitleLabel,
          value: draft.title,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(title: v)),
        ),
        const SizedBox(height: 12),
        AssistantPickTile(
          key: const ValueKey('task-assignee'),
          label: l10n.assistantAssigneeLabel,
          value: draft.assignedTo == null
              ? null
              : (draft.assignedLabel ?? draft.assignedTo),
          placeholder: l10n.assistantPickAssignee,
          heard: draft.assignedText,
          enabled: enabled,
          onTap: () => _pickAssignee(context),
        ),
        const SizedBox(height: 12),
        AssistantDateField(
          label: l10n.assistantDueDateLabel,
          value: draft.dueDate,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(dueDate: v)),
          onClear: () => onChanged(draft.copyWith(clearDueDate: true)),
        ),
        const SizedBox(height: 12),
        AssistantDropdownField(
          key: const ValueKey('task-priority'),
          label: l10n.assistantPriorityLabel,
          value: draft.priority,
          options: priorities,
          enabled: enabled,
          onChanged: (v) {
            if (v != null) onChanged(draft.copyWith(priority: v));
          },
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('task-description'),
          label: l10n.assistantDescriptionLabel,
          value: draft.description,
          maxLines: 4,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(description: v)),
        ),
      ],
    );
  }
}
