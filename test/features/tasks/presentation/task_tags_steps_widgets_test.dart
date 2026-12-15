// Tags and checklist steps in the UI: the board's tag chips, progress strip
// and card chips; the create form's per-subtask assignee, due date and steps;
// and the detail screen's checklist and "Turn into task".
library;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/tasks/data/tasks_repository.dart';
import 'package:jarz_pos/src/features/tasks/models/task_models.dart';
import 'package:jarz_pos/src/features/tasks/presentation/task_detail_screen.dart';
import 'package:jarz_pos/src/features/tasks/presentation/task_labels.dart';
import 'package:jarz_pos/src/features/tasks/state/tasks_providers.dart';
import 'package:jarz_pos/src/features/tasks/presentation/tasks_board_screen.dart';
import 'package:jarz_pos/src/features/tasks/presentation/widgets/task_create_sheet.dart';

class _Repo extends TasksRepository {
  final TaskBoardContext context;
  final TaskBoard board;
  TaskBundle? bundle;
  final List<TaskBoardFilter> filters = [];
  final List<String> calls = [];
  List<NewSubtaskDraft>? createdSubtasks;
  List<String>? createdTags;

  _Repo({required this.context, required this.board, this.bundle})
    : super(Dio());

  @override
  Future<TaskBoardContext> fetchContext() async => context;

  @override
  Future<TaskBoard> fetchBoard(TaskBoardFilter filter) async {
    filters.add(filter);
    return board;
  }

  @override
  Future<TaskBundle> fetchTask(String name) async => bundle!;

  @override
  Future<TaskBundle> setStepDone(String name, String stepId, bool done) async {
    calls.add('step:$stepId:$done');
    return bundle!;
  }

  @override
  Future<TaskBundle> createTask({
    required String title,
    required String assignedTo,
    String? description,
    String priority = TaskPriority.normal,
    DateTime? dueDate,
    String? branch,
    List<NewSubtaskDraft> subtasks = const [],
    List<String> tags = const [],
  }) async {
    createdSubtasks = subtasks;
    createdTags = tags;
    return bundle!;
  }
}

Map<String, dynamic> _card(String name, {bool tagged = false}) => {
  'name': name,
  'title': 'Task $name',
  'status': 'To Do',
  'priority': 'High',
  'assigned_to': 'lm@x',
  'assigned_to_name': 'Line Manager',
  'created_by': 'boss@x',
  'created_by_name': 'Boss',
  if (tagged) ...{
    'tags': [
      {'name': 'Purchasing', 'tag_name': 'Purchasing', 'color': '#8E5B3A'},
    ],
    'parent_task': 'P-1',
    'parent_task_title': 'Launch plan',
  },
};

final _ctx = TaskBoardContext.fromJson({
  'can_access': 1,
  'is_manager': 1,
  'can_create': 1,
  'can_manage_tags': 1,
  'me': {'user': 'boss@x', 'full_name': 'Boss'},
  'users': [
    {'user': 'boss@x', 'full_name': 'Boss'},
    {'user': 'lm@x', 'full_name': 'Line Manager'},
  ],
  'tags': [
    {'name': 'Purchasing', 'tag_name': 'Purchasing', 'color': '#8E5B3A'},
    {'name': 'Launch', 'tag_name': 'Launch', 'color': '#1E88E5'},
  ],
});

TaskBundle _detail() => TaskBundle.fromJson({
  'task': {
    ..._card('TASK-9', tagged: true),
    'child_tasks': [
      {'name': 'TASK-10', 'title': 'Chocolate', 'status': 'To Do'},
    ],
  },
  'subtasks': [
    {
      'id': 's1',
      'title': 'Marshmallow',
      'can_toggle': 1,
      'can_promote': 1,
      'steps': [
        {'id': 'a', 'title': 'Check Mr Mellow', 'is_done': 1},
        {'id': 'b', 'title': 'Check Marshzone', 'is_done': 0},
      ],
      'steps_total': 2,
      'steps_done': 1,
    },
  ],
  'permissions': {'can_edit': 1},
});

Future<void> _pump(
  WidgetTester tester,
  _Repo repo,
  Widget home, {
  Size size = const Size(400, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [tasksRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('board filters by tag, shows progress and card chips', (
    tester,
  ) async {
    final board = TaskBoard.fromJson({
      'columns': {
        'To Do': [_card('A', tagged: true)],
      },
      'tag_progress': {
        'tag': {'name': 'Purchasing', 'tag_name': 'Purchasing'},
        'total': 12,
        'done': 7,
        'overdue': 2,
      },
    });
    final repo = _Repo(context: _ctx, board: board);
    await _pump(tester, repo, const TasksBoardScreen());

    expect(
      find.byKey(const ValueKey('task-tag-filter-Launch')),
      findsOneWidget,
    );
    expect(find.text('Purchasing · 7 of 12 done · 2 overdue'), findsOneWidget);
    // Card chip and the "Part of" line.
    expect(find.text('Part of: Launch plan'), findsOneWidget);

    final launch = find.byKey(const ValueKey('task-tag-filter-Launch'));
    await tester.ensureVisible(launch);
    await tester.pumpAndSettle();
    await tester.tap(launch);
    await tester.pumpAndSettle();
    expect(repo.filters.last.tag, 'Launch');
  });

  testWidgets('create sheet takes assignee, due date and steps per subtask', (
    tester,
  ) async {
    final repo = _Repo(
      context: _ctx,
      board: TaskBoard.fromJson(const {}),
      bundle: _detail(),
    );
    await _pump(
      tester,
      repo,
      Scaffold(body: TaskFormSheet(boardContext: _ctx)),
    );

    final scrollable = find.byType(Scrollable).first;
    await tester.enterText(find.byType(TextFormField).first, 'Buy components');
    // Assignee (required) via the first dropdown.
    await tester.tap(find.byType(DropdownButtonFormField<String?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Line Manager').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('task-tag-Purchasing')));
    await tester.pump();

    final subtaskField = find.widgetWithText(TextField, 'Add a subtask');
    await tester.scrollUntilVisible(subtaskField, 200, scrollable: scrollable);
    await tester.enterText(subtaskField, 'Marshmallow');
    await tester.tap(find.byIcon(Icons.add).last);
    await tester.pumpAndSettle();

    final steps = find.widgetWithText(TextField, 'Checklist');
    await tester.scrollUntilVisible(steps, 200, scrollable: scrollable);
    expect(find.text('Marshmallow'), findsOneWidget);
    expect(find.text('Assigned to'), findsOneWidget);
    await tester.enterText(steps, 'Check Mr Mellow\n\nCheck Marshzone');
    await tester.pump();

    final create = find.text('Create task');
    await tester.scrollUntilVisible(create, 200, scrollable: scrollable);
    await tester.tap(create);
    await tester.pumpAndSettle();

    expect(repo.createdTags, ['Purchasing']);
    expect(repo.createdSubtasks!.single.title, 'Marshmallow');
    expect(repo.createdSubtasks!.single.steps, [
      'Check Mr Mellow',
      'Check Marshzone',
    ]);
  });

  testWidgets('detail shows tags, moved-out link, checklist and promote', (
    tester,
  ) async {
    final repo = _Repo(
      context: _ctx,
      board: TaskBoard.fromJson(const {}),
      bundle: _detail(),
    );
    await _pump(tester, repo, const TaskDetailScreen(taskName: 'TASK-9'));

    expect(find.text('Purchasing'), findsOneWidget);
    expect(find.text('Moved out: Chocolate'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('subtask-checklist-s1')));
    await tester.pumpAndSettle();
    expect(find.text('Check Mr Mellow'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    expect(repo.calls, contains('step:b:true'));

    // The subtask's overflow menu offers "Turn into task".
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    expect(find.text('Turn into task'), findsOneWidget);
  });

  group('mapTaskRule', () {
    late AppLocalizations en;
    late AppLocalizations ar;
    setUpAll(() async {
      en = await AppLocalizations.delegate.load(const Locale('en'));
      ar = await AppLocalizations.delegate.load(const Locale('ar'));
    });

    test('should keep the subtask title and dates in the deadline refusal', () {
      const msg =
          'Subtask "Buy archived mention" is due 2026-12-20, after the task '
          'deadline 2026-12-18.';
      expect(
        mapTaskRule(en, msg),
        'Subtask "Buy archived mention" is due 2026-12-20, after the task '
        'deadline 2026-12-18.',
      );
      final arabic = mapTaskRule(ar, msg)!;
      expect(arabic, contains('Buy archived mention'));
      expect(arabic, contains('2026-12-18'));
      expect(arabic, isNot(contains('Subtask')));
    });

    test('should map the new refusals in Arabic', () {
      for (final msg in [
        'A task can have at most 5 tags',
        'Unknown tag: X',
        'Tag X is disabled',
        'A tag named X already exists',
        'Colour must look like #RRGGBB',
        'A subtask can have at most 30 checklist items',
        'A finished subtask cannot be turned into a task.',
      ]) {
        final text = mapTaskRule(ar, msg);
        expect(text, isNotNull, reason: msg);
        expect(text, isNot(equals(msg)), reason: msg);
      }
    });

    test('should not match a rule on text inside a user-typed title', () {
      expect(mapTaskRule(en, 'Tag "mention archived" is odd'), isNull);
      expect(mapTaskRule(en, 'Unknown view: reason required'), isNull);
    });
  });

  test('failed get_board with a tag drops the tag and retries once', () async {
    final repo = _FlakyRepo();
    final notifier = TaskBoardNotifier(repo, onChanged: () {});
    await notifier.setFilter(const TaskBoardFilter(tag: 'Gone'));
    expect(repo.filters.map((f) => f.tag), ['Gone', null]);
    expect(notifier.state.filter.tag, isNull);
    expect(notifier.state.board, isNotNull);
    expect(notifier.state.error, isNull);
    notifier.dispose();
  });
}

class _FlakyRepo extends TasksRepository {
  final List<TaskBoardFilter> filters = [];
  _FlakyRepo() : super(Dio());

  @override
  Future<TaskBoard> fetchBoard(TaskBoardFilter filter) async {
    filters.add(filter);
    if (filter.tag != null) throw Exception('Unknown tag');
    return TaskBoard.fromJson(const {});
  }
}
