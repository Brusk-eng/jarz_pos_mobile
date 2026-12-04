import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_ref_picker.dart';
import 'task_subtasks_editor.dart';

/// Editable follow-up on ONE existing task: which task, then the operations
/// (move, reassign, due date, priority, new / finished subtasks, a note).
class TaskUpdateDraftCard extends StatelessWidget {
  const TaskUpdateDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final TaskUpdateDraft draft;
  final ValueChanged<TaskUpdateDraft> onChanged;
  final bool enabled;

  TaskUpdateOps get _ops => draft.ops;

  void _setOps(TaskUpdateOps ops) => onChanged(draft.copyWith(ops: ops));

  Future<void> _pickTask(BuildContext context) async {
    final hit = await showAssistantRefPicker(
      context,
      kind: AssistantRefKind.task,
      title: context.l10n.assistantPickTask,
      initialQuery: draft.task.isPicked ? null : draft.task.title,
    );
    if (hit == null) return;
    onChanged(draft.withTask(hit.value, hit.label));
  }

  Future<void> _pickReassign(BuildContext context) async {
    final hit = await showAssistantRefPicker(
      context,
      kind: AssistantRefKind.user,
      title: context.l10n.assistantPickAssignee,
    );
    if (hit == null) return;
    _setOps(_ops.copyWith(reassignTo: hit.value, reassignLabel: hit.label));
  }

  String _statusLabel(dynamic l10n, String status) {
    switch (status) {
      case 'To Do':
        return l10n.tasksStatusToDo as String;
      case 'In Progress':
        return l10n.tasksStatusInProgress as String;
      case 'In Review':
        return l10n.tasksStatusInReview as String;
      case 'Done':
        return l10n.tasksStatusDone as String;
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final task = draft.task;
    final statuses = [
      for (final s in const ['To Do', 'In Progress', 'In Review', 'Done'])
        AssistantOption(value: s, label: _statusLabel(l10n, s)),
    ];
    final priorities = <AssistantOption>[
      AssistantOption(value: 'Normal', label: l10n.tasksPriorityNormal),
      AssistantOption(value: 'High', label: l10n.tasksPriorityHigh),
      AssistantOption(value: 'Urgent', label: l10n.tasksPriorityUrgent),
    ];
    final summary = [
      if (task.assigneeLabel ?? task.assignee case final who?) who,
      if (task.status != null) _statusLabel(l10n, task.status!),
      if (task.dueDate != null) task.dueDate!,
    ].join(' · ');
    final open = task.subtasks.where((s) => !s.done).toList();
    final done = task.subtasks.where((s) => s.done).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.edit_note_outlined,
          title: l10n.assistantTaskUpdateTitle,
        ),
        AssistantPickTile(
          key: const ValueKey('tu-task'),
          label: l10n.assistantTaskLabel,
          value: task.isPicked ? (task.title ?? task.name) : null,
          placeholder: l10n.assistantPickTask,
          heard: task.isPicked ? null : task.title,
          subtitle: summary.isEmpty ? null : summary,
          enabled: enabled,
          onTap: () => _pickTask(context),
        ),
        if (task.subtasks.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(l10n.assistantSubtasksLabel, style: theme.textTheme.titleSmall),
          for (final s in done)
            CheckboxListTile(
              key: ValueKey('tu-done-already-${s.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: true,
              onChanged: null,
              title: Text(s.title ?? s.id),
            ),
          for (final s in open)
            CheckboxListTile(
              key: ValueKey('tu-done-${s.id}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _ops.doneSubtasks.contains(s.id),
              onChanged: !enabled
                  ? null
                  : (v) => _setOps(
                      _ops.copyWith(
                        doneSubtasks: v == true
                            ? [..._ops.doneSubtasks, s.id]
                            : [
                                for (final d in _ops.doneSubtasks)
                                  if (d != s.id) d,
                              ],
                      ),
                    ),
              title: Text(s.title ?? s.id),
              subtitle: s.assigneeLabel == null ? null : Text(s.assigneeLabel!),
            ),
        ],
        const SizedBox(height: 12),
        AssistantDropdownField(
          key: const ValueKey('tu-status'),
          label: l10n.assistantNewStatusLabel,
          value: _ops.newStatus,
          options: statuses,
          noneLabel: l10n.assistantNoneOption,
          enabled: enabled,
          onChanged: (v) => _setOps(
            v == null
                ? _ops.copyWith(clearNewStatus: true)
                : _ops.copyWith(newStatus: v),
          ),
        ),
        const SizedBox(height: 12),
        AssistantPickTile(
          key: const ValueKey('tu-reassign'),
          label: l10n.assistantReassignLabel,
          value: _ops.reassignTo == null
              ? null
              : (_ops.reassignLabel ?? _ops.reassignTo),
          placeholder: l10n.assistantNoneOption,
          enabled: enabled,
          onTap: () => _pickReassign(context),
        ),
        if (_ops.reassignTo != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('tu-reassign-clear'),
              onPressed: enabled
                  ? () => _setOps(_ops.copyWith(clearReassign: true))
                  : null,
              child: Text(l10n.commonClear),
            ),
          ),
        const SizedBox(height: 12),
        AssistantDateField(
          key: const ValueKey('tu-due'),
          label: l10n.assistantDueDateLabel,
          value: _ops.dueDate,
          enabled: enabled,
          onChanged: (v) => _setOps(_ops.copyWith(dueDate: v)),
          onClear: () => _setOps(_ops.copyWith(clearDueDate: true)),
        ),
        const SizedBox(height: 12),
        AssistantDropdownField(
          key: const ValueKey('tu-priority'),
          label: l10n.assistantPriorityLabel,
          value: _ops.priority,
          options: priorities,
          noneLabel: l10n.assistantNoneOption,
          enabled: enabled,
          onChanged: (v) => _setOps(
            v == null
                ? _ops.copyWith(clearPriority: true)
                : _ops.copyWith(priority: v),
          ),
        ),
        const SizedBox(height: 12),
        TaskSubtasksEditor(
          keyPrefix: 'tu-new',
          subtasks: _ops.addSubtasks,
          enabled: enabled,
          onChanged: (list) => _setOps(_ops.copyWith(addSubtasks: list)),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('tu-comment'),
          label: l10n.assistantCommentLabel,
          value: _ops.comment,
          maxLines: 3,
          enabled: enabled,
          onChanged: (v) => _setOps(_ops.copyWith(comment: v)),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('tu-log'),
          label: l10n.assistantProgressLabel,
          value: _ops.log,
          maxLines: 3,
          enabled: enabled,
          onChanged: (v) => _setOps(_ops.copyWith(log: v)),
        ),
        SwitchListTile(
          key: const ValueKey('tu-archive'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.assistantArchiveLabel),
          value: _ops.archive,
          onChanged: enabled ? (v) => _setOps(_ops.copyWith(archive: v)) : null,
        ),
        if (task.isPicked && !_ops.hasAny)
          Text(
            l10n.assistantTaskUpdateNoOps,
            style: theme.textTheme.bodySmall?.copyWith(
              color: kAssistantWarnColor,
            ),
          ),
      ],
    );
  }
}
