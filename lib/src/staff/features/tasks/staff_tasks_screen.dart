import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/l10n/staff_strings.dart';
import '../requests/staff_error_text.dart';
import 'staff_json.dart';
import 'staff_tasks_providers.dart';

/// My tasks grouped by status. Pull to refresh.
class StaffTasksScreen extends ConsumerWidget {
  const StaffTasksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(staffMyTasksProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'My tasks', 'مهامي'))),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(staffMyTasksProvider);
          await ref.read(staffMyTasksProvider.future).catchError((_) => <Never>[]);
        },
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => _Scrollable(
            child: _Message(
              icon: Icons.error_outline,
              text: staffErrorText(context, e),
              action: TextButton(
                onPressed: () => ref.invalidate(staffMyTasksProvider),
                child: Text(tr(context, 'Retry', 'حاول تاني')),
              ),
            ),
          ),
          data: (tasks) {
            if (tasks.isEmpty) {
              return _Scrollable(
                child: _Message(
                  icon: Icons.task_alt,
                  text: tr(context, 'No tasks assigned to you.',
                      'مفيش مهام عليك دلوقتي.'),
                ),
              );
            }
            final groups = <String, List<Map<String, dynamic>>>{};
            for (final t in tasks) {
              groups.putIfAbsent(str(t['status'], 'To Do'), () => []).add(t);
            }
            final order = [
              ...staffTaskStatuses.where(groups.containsKey),
              ...groups.keys.where((k) => !staffTaskStatuses.contains(k)),
            ];
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              children: [
                for (final status in order) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
                    child: Row(children: [
                      Icon(Icons.circle,
                          size: 10, color: staffTaskStatusColor(status)),
                      const SizedBox(width: 8),
                      Text(
                        '${staffTaskStatusLabel(context, status)} (${groups[status]!.length})',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ]),
                  ),
                  for (final t in groups[status]!) _TaskCard(task: t),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.task});
  final Map<String, dynamic> task;

  @override
  Widget build(BuildContext context) {
    final name = str(task['name']);
    final due = dateOnly(pick(task, ['due_date', 'due']));
    final overdue = boolOf(task['is_overdue']);
    final total = numOf(task['subtasks_total'])?.toInt() ?? 0;
    final done = numOf(task['subtasks_done'])?.toInt() ?? 0;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        title: Text(pick(task, ['title', 'subject', 'name'])),
        subtitle: Wrap(spacing: 12, children: [
          if (due.isNotEmpty)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.event,
                  size: 14, color: overdue ? scheme.error : scheme.outline),
              const SizedBox(width: 4),
              Text(due,
                  style:
                      TextStyle(color: overdue ? scheme.error : null)),
            ]),
          if (total > 0)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.checklist, size: 14, color: scheme.outline),
              const SizedBox(width: 4),
              Text('$done/$total'),
            ]),
        ]),
        trailing: const Icon(Icons.chevron_right),
        onTap: name.isEmpty
            ? null
            : () => context.push('/tasks/${Uri.encodeComponent(name)}'),
      ),
    );
  }
}

class _Scrollable extends StatelessWidget {
  const _Scrollable({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight),
            child: Center(child: child),
          ),
        ),
      );
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});
  final IconData icon;
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center),
          if (action != null) action!,
        ]),
      );
}
