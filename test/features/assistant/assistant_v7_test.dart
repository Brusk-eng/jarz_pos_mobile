import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/presentation/assistant_screen.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/task_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/task_update_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';

Widget _host(Widget child, {String locale = 'en'}) => ProviderScope(
  child: MaterialApp(
    locale: Locale(locale),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: child,
      ),
    ),
  ),
);

void _big(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 4800);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Finder _field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextField),
);

Map<String, dynamic> _updateJson() => {
  'task': {
    'name': 'TASK-0007',
    'title': 'Fix the freezer',
    'assignee': 'ahmed@x.com',
    'assignee_label': 'Ahmed',
    'status': 'In Progress',
    'due_date': '2026-12-06',
    'priority': 'High',
    'subtasks': [
      {'id': 'S1', 'title': 'Call the technician', 'done': false},
      {'id': 'S2', 'title': 'Buy a part', 'done': true},
    ],
  },
  'ops': {
    'new_status': 'In Review',
    'comment': 'Follow up: status?',
    'add_subtasks': [
      {'title': 'Test it', 'assigned_to': 'ahmed@x.com'},
    ],
    'done_subtasks': ['S1'],
    'archive': false,
  },
};

void main() {
  group('models', () {
    test('task draft parses subtasks and branch, and without them', () {
      final d = TaskDraft.fromJson({
        'title': 'Deep clean',
        'assigned_to': 'a@x.com',
        'branch': 'Dokki',
        'subtasks': [
          {
            'title': 'Mop',
            'assigned_to': 'b@x.com',
            'assigned_label': 'Bob',
            'assigned_text': 'bob',
            'due_date': '2026-12-07',
          },
          {'title': '  '},
        ],
      });
      expect(d.branch, 'Dokki');
      expect(d.subtasks.length, 2);
      expect(d.subtasks.first.assignedLabel, 'Bob');
      final sent = d.toJson();
      // Blank subtasks are not sent.
      expect((sent['subtasks'] as List).length, 1);
      expect((sent['subtasks'] as List).single['due_date'], '2026-12-07');
      expect(d.isComplete, isTrue);

      final old = TaskDraft.fromJson({'title': 'x', 'assigned_to': 'a@x.com'});
      expect(old.subtasks, isEmpty);
      expect(old.toJson()['subtasks'], isEmpty);
    });

    test('task_update parses, round-trips and completes only with an op', () {
      final r = AssistantInterpretResult.fromJson({
        'request': 'AST-1',
        'kind': 'task_update',
        'draft': _updateJson(),
      });
      final d = r.draft as TaskUpdateDraft;
      expect(d.task.name, 'TASK-0007');
      expect(d.task.subtasks.length, 2);
      expect(d.task.subtasks[1].done, isTrue);
      expect(d.ops.newStatus, 'In Review');
      expect(d.ops.doneSubtasks, ['S1']);
      expect(d.ops.addSubtasks.single.title, 'Test it');
      expect(d.isComplete, isTrue);
      final j = d.toJson();
      expect((j['task'] as Map)['name'], 'TASK-0007');
      expect((j['ops'] as Map)['done_subtasks'], ['S1']);
      expect((j['ops'] as Map)['archive'], false);

      const empty = TaskUpdateDraft(task: TaskUpdateTarget(name: 'T'));
      expect(empty.isComplete, isFalse);
      expect(
        empty.copyWith(ops: const TaskUpdateOps(archive: true)).isComplete,
        isTrue,
      );
      expect(const TaskUpdateDraft().isComplete, isFalse);
      // Another task drops the ticked subtask ids of the old one.
      final moved = d.withTask('TASK-9', 'Other');
      expect(moved.ops.doneSubtasks, isEmpty);
      expect(moved.task.subtasks, isEmpty);
    });

    test('the kind is selectable and ref hits accept description', () {
      expect(AssistantKind.selectable, contains(AssistantKind.taskUpdate));
      final hit = AssistantRefHit.fromJson({
        'value': 'TASK-1',
        'label': 'Freezer',
        'description': 'Ahmed · To Do',
      });
      expect(hit.sub, 'Ahmed · To Do');
    });

    test('v6: blocked_make starts on Count when Count is allowed', () {
      final fix = AssistantShortageFix.tryParse({
        'items': [
          {
            'item_code': 'BLUE',
            'missing': 2,
            'method': 'make',
            'allowed': ['make', 'count'],
            'blocked_make': true,
          },
          {
            'item_code': 'MIX',
            'missing': 1,
            'method': 'make',
            'allowed': ['make', 'count'],
          },
        ],
      })!;
      expect(fix.methodFor(fix.items[0]), 'count');
      expect(fix.methodFor(fix.items[1]), 'make');
      expect(fix.toJson()['choices'], {'BLUE': 'count', 'MIX': 'make'});
      // An explicit pick still wins.
      expect(fix.withChoice('BLUE', 'make').methodFor(fix.items[0]), 'make');
    });
  });

  group('cards', () {
    testWidgets('task card edits subtasks and branch', (tester) async {
      _big(tester);
      var draft = TaskDraft.fromJson({
        'title': 'Deep clean',
        'assigned_to': 'a@x.com',
        'assigned_label': 'Amr',
        'subtasks': [
          {'title': 'Mop', 'assigned_text': 'bob'},
        ],
      });
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => TaskDraftCard(
              draft: draft,
              branches: const ['Dokki', 'Nasr City'],
              onChanged: (d) => setState(() => draft = d),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(TaskDraftCard)),
      );
      expect(find.text(l10n.assistantSubtasksLabel), findsOneWidget);
      final id = draft.subtasks.single.id;
      await tester.enterText(_field('sub-title-$id'), 'Mop floors');
      await tester.pump();
      expect(draft.subtasks.single.title, 'Mop floors');

      await tester.tap(find.byKey(const ValueKey('sub-add')));
      await tester.pumpAndSettle();
      expect(draft.subtasks.length, 2);

      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();
      expect(draft.subtasks.length, 1);

      await tester.tap(find.byKey(const ValueKey('task-branch')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dokki').last);
      await tester.pumpAndSettle();
      expect(draft.branch, 'Dokki');
    });

    for (final locale in ['en', 'ar']) {
      testWidgets('task_update card ops ($locale)', (tester) async {
        _big(tester);
        var draft = TaskUpdateDraft.fromJson(_updateJson());
        await tester.pumpWidget(
          _host(
            StatefulBuilder(
              builder: (context, setState) => TaskUpdateDraftCard(
                draft: draft,
                onChanged: (d) => setState(() => draft = d),
              ),
            ),
            locale: locale,
          ),
        );
        await tester.pumpAndSettle();
        final l10n = AppLocalizations.of(
          tester.element(find.byType(TaskUpdateDraftCard)),
        );
        expect(find.text('Fix the freezer'), findsOneWidget);
        // S1 starts ticked from the draft; S2 is already done on the task.
        CheckboxListTile box(String k) =>
            tester.widget<CheckboxListTile>(find.byKey(ValueKey(k)));
        expect(box('tu-done-S1').value, isTrue);
        expect(box('tu-done-already-S2').onChanged, isNull);

        await tester.tap(find.byKey(const ValueKey('tu-done-S1')));
        await tester.pump();
        expect(draft.ops.doneSubtasks, isEmpty);
        await tester.tap(find.byKey(const ValueKey('tu-done-S1')));
        await tester.pump();
        expect(draft.ops.doneSubtasks, ['S1']);

        await tester.enterText(_field('tu-comment'), 'chase Ahmed');
        await tester.pump();
        expect(draft.ops.comment, 'chase Ahmed');

        await tester.ensureVisible(find.byKey(const ValueKey('tu-archive')));
        await tester.tap(find.byKey(const ValueKey('tu-archive')));
        await tester.pump();
        expect(draft.ops.archive, isTrue);

        await tester.tap(find.byKey(const ValueKey('tu-new-add')));
        await tester.pumpAndSettle();
        expect(draft.ops.addSubtasks.length, 2);
        expect(find.text(l10n.assistantSubtasksLabel), findsWidgets);
      });
    }
  });

  testWidgets('kind chip "Update task" is offered for task_update', (
    tester,
  ) async {
    _big(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          assistantNotifierProvider.overrideWith(
            (ref) => AssistantNotifier(_Repo()),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const AssistantScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AssistantScreen)),
    );
    await tester.tap(find.byKey(const ValueKey('assistant-mode-pill')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.assistantKindTaskUpdate), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'follow up freezer');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send));
    await tester.pumpAndSettle();
    expect(find.byType(TaskUpdateDraftCard), findsOneWidget);
    // An operation is present, so Confirm is on.
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('confirm-0')))
          .onPressed,
      isNotNull,
    );
  });
}

class _Repo extends AssistantRepository {
  _Repo() : super(Dio());

  @override
  Future<AssistantInterpretResult> interpret({
    String? text,
    String? audioData,
    String? audioMime,
    String? imageData,
    String? imageMime,
    String? kind,
    String? posProfile,
    String? followUpOf,
    String? thread,
    List<AssistantImageInput>? images,
  }) async => AssistantInterpretResult.fromJson({
    'request': 'AST-1',
    'kind': 'task_update',
    'draft': _updateJson(),
  });

  @override
  Future<AssistantBootstrap> bootstrap() async => AssistantBootstrap.fromJson({
    'kinds': {'task_update': true, 'task': true},
    'pos_profiles': [],
    'today': '2026-12-04',
  });
}
