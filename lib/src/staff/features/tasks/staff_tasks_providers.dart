import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';
import 'staff_json.dart';

const staffTaskStatuses = ['To Do', 'In Progress', 'In Review', 'Done'];

String staffTaskStatusLabel(BuildContext c, String status) {
  switch (status) {
    case 'To Do':
      return tr(c, 'To do', 'للعمل');
    case 'In Progress':
      return tr(c, 'In progress', 'شغّال عليها');
    case 'In Review':
      return tr(c, 'In review', 'بتتراجع');
    case 'Done':
      return tr(c, 'Done', 'خلصت');
  }
  return status;
}

Color staffTaskStatusColor(String status) {
  switch (status) {
    case 'In Progress':
      return Colors.blue;
    case 'In Review':
      return Colors.orange;
    case 'Done':
      return Colors.green;
  }
  return Colors.blueGrey;
}

/// My tasks, flattened from either `{tasks:[..]}` or `{columns:{status:[..]}}`.
final staffMyTasksProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final api = ref.watch(staffApiProvider);
  final res = await api.get('jarz_pos.api.staff.get_my_tasks');
  if (res['ok'] == false) {
    throw StaffApiException(
      '${res['code'] ?? 'OTHER'}',
      '${res['message'] ?? 'Could not load tasks.'}',
    );
  }
  final out = <Map<String, dynamic>>[];
  final tasks = res['tasks'] ?? res['items'];
  if (tasks is List) {
    out.addAll(asMapList(tasks));
  } else if (res['columns'] is Map) {
    final cols = asMap(res['columns']);
    cols.forEach((status, cards) {
      for (final c in asMapList(cards)) {
        out.add({'status': status, ...c});
      }
    });
  }
  return out;
});

/// One task: `{task:{..}, subtasks, entries, permissions}` (or a flat task map).
final staffTaskDetailProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, name) async {
  final api = ref.watch(staffApiProvider);
  final res = await api.get('jarz_pos.api.staff.get_my_task', {'name': name});
  if (res['ok'] == false) {
    throw StaffApiException(
      '${res['code'] ?? 'OTHER'}',
      '${res['message'] ?? 'Task not found.'}',
    );
  }
  return res;
});
