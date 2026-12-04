import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_ref_picker.dart';

/// The checklist of a new task: add, remove, title, who, when. Used by the
/// task card and by the "add subtasks" part of a task update.
class TaskSubtasksEditor extends StatelessWidget {
  const TaskSubtasksEditor({
    super.key,
    required this.subtasks,
    required this.onChanged,
    this.enabled = true,
    this.keyPrefix = 'sub',
  });

  final List<TaskSubtaskDraft> subtasks;
  final ValueChanged<List<TaskSubtaskDraft>> onChanged;
  final bool enabled;
  final String keyPrefix;

  void _replace(TaskSubtaskDraft sub) =>
      onChanged([for (final s in subtasks) s.id == sub.id ? sub : s]);

  TaskSubtaskDraft _current(TaskSubtaskDraft sub) =>
      subtasks.firstWhere((s) => s.id == sub.id, orElse: () => sub);

  Future<void> _pickPerson(BuildContext context, TaskSubtaskDraft sub) async {
    final hit = await showAssistantRefPicker(
      context,
      kind: AssistantRefKind.user,
      title: context.l10n.assistantPickAssignee,
      initialQuery: sub.assignedTo == null ? sub.assignedText : null,
    );
    if (hit == null) return;
    _replace(
      _current(sub).copyWith(assignedTo: hit.value, assignedLabel: hit.label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.assistantSubtasksLabel, style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        for (final sub in subtasks)
          AssistantLineCard(
            key: ValueKey('$keyPrefix-${sub.id}'),
            warn: sub.title == null || sub.title!.trim().isEmpty,
            enabled: enabled,
            onDelete: () => onChanged([
              for (final s in subtasks)
                if (s.id != sub.id) s,
            ]),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AssistantTextField(
                  key: ValueKey('$keyPrefix-title-${sub.id}'),
                  label: l10n.assistantSubtaskTitleLabel,
                  value: sub.title,
                  enabled: enabled,
                  onChanged: (v) => _replace(_current(sub).copyWith(title: v)),
                ),
                const SizedBox(height: 8),
                AssistantPickTile(
                  key: ValueKey('$keyPrefix-who-${sub.id}'),
                  label: l10n.assistantAssigneeLabel,
                  value: sub.assignedTo == null
                      ? null
                      : (sub.assignedLabel ?? sub.assignedTo),
                  placeholder: l10n.assistantPickAssignee,
                  heard: sub.assignedText,
                  enabled: enabled,
                  onTap: () => _pickPerson(context, sub),
                ),
                const SizedBox(height: 8),
                AssistantDateField(
                  label: l10n.assistantDueDateLabel,
                  value: sub.dueDate,
                  enabled: enabled,
                  onChanged: (v) =>
                      _replace(_current(sub).copyWith(dueDate: v)),
                  onClear: () =>
                      _replace(_current(sub).copyWith(clearDueDate: true)),
                ),
              ],
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: ValueKey('$keyPrefix-add'),
            onPressed: enabled
                ? () => onChanged([...subtasks, TaskSubtaskDraft()])
                : null,
            icon: const Icon(Icons.add),
            label: Text(l10n.assistantAddSubtask),
          ),
        ),
      ],
    );
  }
}
