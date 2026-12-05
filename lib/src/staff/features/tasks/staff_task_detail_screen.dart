import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';
import '../requests/staff_error_text.dart';
import 'staff_json.dart';
import 'staff_tasks_providers.dart';

/// Task details: description, subtasks (read), entries, status moves the
/// assignee may make, and adding a note entry.
class StaffTaskDetailScreen extends ConsumerStatefulWidget {
  const StaffTaskDetailScreen({super.key, required this.name});
  final String name;

  @override
  ConsumerState<StaffTaskDetailScreen> createState() =>
      _StaffTaskDetailScreenState();
}

class _StaffTaskDetailScreenState extends ConsumerState<StaffTaskDetailScreen> {
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// Run a mutating call; `{ok:false}` and thrown errors become a snackbar.
  Future<bool> _run(Future<Map<String, dynamic>> Function() call) async {
    setState(() => _busy = true);
    try {
      final res = await call();
      if (res['ok'] == false) {
        if (mounted) _toast(staffErrorText(context, res));
        return false;
      }
      ref.invalidate(staffTaskDetailProvider(widget.name));
      ref.invalidate(staffMyTasksProvider);
      return true;
    } catch (e) {
      if (mounted) _toast(staffErrorText(context, e));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setStatus(String status) => _run(() => ref
      .read(staffApiProvider)
      .post('jarz_pos.api.staff.set_my_task_status',
          {'name': widget.name, 'status': status}));

  Future<void> _addNote() async {
    final text = _note.text.trim();
    if (text.isEmpty) return;
    final ok = await _run(() => ref
        .read(staffApiProvider)
        .post('jarz_pos.api.staff.add_my_task_entry',
            {'name': widget.name, 'text': text}));
    if (ok) _note.clear();
  }

  /// Moves an assignee may make. The backend is the judge; this only decides
  /// which buttons to offer.
  List<String> _moves(String status) {
    switch (status) {
      case 'To Do':
        return ['In Progress', 'In Review'];
      case 'In Progress':
        return ['To Do', 'In Review'];
      case 'In Review':
        return ['In Progress'];
    }
    return [];
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(staffTaskDetailProvider(widget.name));
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Task', 'المهمة'))),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(staffErrorText(context, e), textAlign: TextAlign.center),
              TextButton(
                onPressed: () =>
                    ref.invalidate(staffTaskDetailProvider(widget.name)),
                child: Text(tr(context, 'Retry', 'حاول تاني')),
              ),
            ]),
          ),
        ),
        data: (data) {
          final task = data['task'] is Map ? asMap(data['task']) : data;
          final status = str(task['status'], 'To Do');
          final subtasks = asMapList(data['subtasks']);
          final entries = asMapList(data['entries'])
              .where((e) => str(e['content']).isNotEmpty)
              .toList();
          final desc = str(task['description']);
          final due = dateOnly(pick(task, ['due_date', 'due']));
          final mine = data['my_transitions'];
          final moves = mine is List
              ? mine.map((e) => e.toString()).toList()
              : _moves(status);
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(staffTaskDetailProvider(widget.name));
              await ref
                  .read(staffTaskDetailProvider(widget.name).future)
                  .catchError((_) => <String, dynamic>{});
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                Text(pick(task, ['title', 'subject', 'name']),
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  Chip(
                    label: Text(staffTaskStatusLabel(context, status)),
                    backgroundColor:
                        staffTaskStatusColor(status).withValues(alpha: .15),
                  ),
                  if (due.isNotEmpty)
                    Chip(
                      avatar: const Icon(Icons.event, size: 16),
                      label: Text(due),
                    ),
                ]),
                if (desc.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(desc),
                ],
                if (moves.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final m in moves)
                      FilledButton.tonal(
                        onPressed: _busy ? null : () => _setStatus(m),
                        child: Text(
                            '${tr(context, 'Move to', 'انقلها لـ')} ${staffTaskStatusLabel(context, m)}'),
                      ),
                  ]),
                ],
                if (subtasks.isNotEmpty) ...[
                  const Divider(height: 32),
                  Text(tr(context, 'Subtasks', 'المهام الفرعية'),
                      style: Theme.of(context).textTheme.titleMedium),
                  for (final s in subtasks)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(boolOf(s['is_done'])
                          ? Icons.check_box
                          : Icons.check_box_outline_blank),
                      title: Text(str(s['title'])),
                      subtitle: dateOnly(str(s['due_date'])).isEmpty
                          ? null
                          : Text(dateOnly(str(s['due_date']))),
                    ),
                ],
                const Divider(height: 32),
                Text(tr(context, 'Notes', 'الملاحظات'),
                    style: Theme.of(context).textTheme.titleMedium),
                if (entries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(tr(context, 'No notes yet.', 'مفيش ملاحظات لسه.')),
                  ),
                for (final e in entries)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(str(e['content'])),
                    subtitle: Text(
                        '${pick(e, ['author_name', 'author'])} · ${dateOnly(str(e['creation']))}'),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: _note,
                  minLines: 1,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: tr(context, 'Add a note', 'ضيف ملاحظة'),
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.send),
                      tooltip: tr(context, 'Send', 'ابعت'),
                      onPressed: _busy ? null : _addNote,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
