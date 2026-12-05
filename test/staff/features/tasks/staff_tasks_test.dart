import 'package:flutter/material.dart' show Icons, EditableText;
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/staff/features/tasks/staff_task_detail_screen.dart';
import 'package:jarz_pos/src/staff/features/tasks/staff_tasks_screen.dart';

import 'fake_staff_api.dart';

void main() {
  testWidgets('tasks screen groups by status', (tester) async {
    final api = FakeStaffApi((m, a) => {
          'ok': true,
          'tasks': [
            {'name': 'T1', 'title': 'Clean fridge', 'status': 'To Do'},
            {'name': 'T2', 'title': 'Count jars', 'status': 'In Progress',
             'due_date': '2026-12-06', 'subtasks_total': 2, 'subtasks_done': 1},
          ],
        });
    await tester.pumpWidget(staffTestApp(api, const StaffTasksScreen()));
    await tester.pumpAndSettle();
    expect(find.text('To do (1)'), findsOneWidget);
    expect(find.text('In progress (1)'), findsOneWidget);
    expect(find.text('Clean fridge'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
  });

  testWidgets('tasks screen shows empty state', (tester) async {
    final api = FakeStaffApi((m, a) => {'ok': true, 'tasks': []});
    await tester.pumpWidget(staffTestApp(api, const StaffTasksScreen()));
    await tester.pumpAndSettle();
    expect(find.text('No tasks assigned to you.'), findsOneWidget);
  });

  testWidgets('detail moves status and adds a note', (tester) async {
    final api = FakeStaffApi((m, a) {
      if (m.endsWith('get_my_task')) {
        return {
          'ok': true,
          'task': {'name': 'T1', 'title': 'Clean fridge', 'status': 'To Do',
                   'description': 'Deep clean'},
          'subtasks': [{'id': 's', 'title': 'Shelves', 'is_done': true}],
          'entries': [
            {'name': 'e1', 'content': 'started', 'author_name': 'Ali',
             'creation': '2026-12-05 10:00:00'}
          ],
        };
      }
      return {'ok': true};
    });
    await tester.pumpWidget(
        staffTestApp(api, const StaffTaskDetailScreen(name: 'T1')));
    await tester.pumpAndSettle();
    expect(find.text('Deep clean'), findsOneWidget);
    expect(find.text('Shelves'), findsOneWidget);
    expect(find.text('started'), findsOneWidget);

    await tester.tap(find.text('Move to In progress'));
    await tester.pumpAndSettle();
    final c = api.callsTo('set_my_task_status').single;
    expect(c.args, {'name': 'T1', 'status': 'In Progress'});

    await tester.enterText(find.byType(EditableText).last, 'done half');
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(api.callsTo('add_my_task_entry').single.args,
        {'name': 'T1', 'text': 'done half'});
  });
}
