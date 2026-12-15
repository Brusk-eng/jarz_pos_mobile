import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/localization_extensions.dart';
import '../data/tasks_repository.dart';
import '../models/task_models.dart';
import '../state/tasks_providers.dart';
import 'task_labels.dart';

/// Preset colours a tag can take (the server stores the hex).
const taskTagPresetColors = [
  '#8E5B3A',
  '#E53935',
  '#F4511E',
  '#F9A825',
  '#43A047',
  '#00897B',
  '#1E88E5',
  '#3949AB',
  '#8E24AA',
  '#6B7280',
];

/// Manager-only tag list: add, rename, recolour, disable.
class TaskTagsScreen extends ConsumerWidget {
  const TaskTagsScreen({super.key});

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, {
    TaskTagInfo? existing,
  }) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _TagDialog(existing: existing),
    );
    if (saved == true) ref.invalidate(taskTagsProvider);
  }

  Future<void> _toggleDisabled(
    BuildContext context,
    WidgetRef ref,
    TaskTagInfo info,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(tasksRepositoryProvider)
          .saveTag(
            tagName: info.tag.tagName,
            color: info.tag.color,
            disabled: !info.disabled,
            name: info.tag.name,
          );
      ref.invalidate(taskTagsProvider);
    } catch (e) {
      if (context.mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(taskErrorMessage(context, e))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tags = ref.watch(taskTagsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.tasksManageTags)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, ref),
        icon: const Icon(Icons.add),
        label: Text(l10n.tasksTagAdd),
      ),
      body: tags.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(taskErrorMessage(context, e), textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => ref.invalidate(taskTagsProvider),
                  child: Text(l10n.commonRetry),
                ),
              ],
            ),
          ),
        ),
        data: (list) {
          if (list.isEmpty) {
            return Center(child: Text(l10n.tasksTagsEmptyManage));
          }
          return ListView.separated(
            padding: const EdgeInsets.only(bottom: 88),
            itemCount: list.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final info = list[i];
              return ListTile(
                key: ValueKey('task-tag-row-${info.tag.name}'),
                leading: CircleAvatar(
                  radius: 10,
                  backgroundColor: Color(info.tag.colorValue),
                ),
                title: Text(
                  info.tag.display,
                  style: info.disabled
                      ? TextStyle(color: Theme.of(context).disabledColor)
                      : null,
                ),
                subtitle: Text(
                  [
                    l10n.tasksTagTaskCount(info.taskCount),
                    if (info.disabled) l10n.tasksTagDisabledBadge,
                  ].join(' · '),
                ),
                onTap: () => _edit(context, ref, existing: info),
                trailing: TextButton(
                  onPressed: () => _toggleDisabled(context, ref, info),
                  child: Text(
                    info.disabled ? l10n.tasksTagEnable : l10n.tasksTagDisable,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _TagDialog extends ConsumerStatefulWidget {
  final TaskTagInfo? existing;
  const _TagDialog({this.existing});

  @override
  ConsumerState<_TagDialog> createState() => _TagDialogState();
}

class _TagDialogState extends ConsumerState<_TagDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.existing?.tag.tagName ?? '',
  );
  late String _color = _initialColor();
  bool _saving = false;

  String _initialColor() {
    final current = widget.existing?.tag.color.toUpperCase();
    if (current != null && taskTagPresetColors.contains(current)) {
      return current;
    }
    return widget.existing?.tag.color ?? taskTagPresetColors.last;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final text = _name.text.trim();
    if (text.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final existing = widget.existing;
      await ref
          .read(tasksRepositoryProvider)
          .saveTag(
            tagName: text,
            color: _color,
            disabled: existing?.disabled ?? false,
            name: existing?.tag.name,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(content: Text(taskErrorMessage(context, e))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(
        widget.existing == null ? l10n.tasksTagAdd : l10n.tasksTagEdit,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: 60,
              decoration: InputDecoration(
                labelText: l10n.tasksTagName,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Text(l10n.tasksTagColor),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final hex in taskTagPresetColors)
                  InkWell(
                    key: ValueKey('task-tag-color-$hex'),
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _color = hex),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Color(taskParseHexColor(hex)!),
                        shape: BoxShape.circle,
                        border: Border.all(
                          width: 3,
                          color: _color.toUpperCase() == hex
                              ? Theme.of(context).colorScheme.onSurface
                              : Colors.transparent,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(l10n.commonSave),
        ),
      ],
    );
  }
}
