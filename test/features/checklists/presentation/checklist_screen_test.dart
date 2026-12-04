// The staff "Today's checklist" screen against a fake repository: pending,
// done and late cards, the "for you" section, the progress ring, the one-
// button sheet that ticks an item, the out-of-range warning before a reading
// is saved, and the same screen laid out in Arabic.
library;

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/checklists/data/checklists_repository.dart';
import 'package:jarz_pos/src/features/checklists/models/checklist_models.dart';
import 'package:jarz_pos/src/features/checklists/presentation/checklist_screen.dart';

class _FakeRepo extends ChecklistsRepository {
  Map<String, dynamic> payload;
  final List<String> calls = [];
  double? lastValue;

  _FakeRepo(this.payload) : super(Dio());

  @override
  Future<MyChecklist> fetchMine({String? location}) async {
    calls.add('mine:${location ?? ''}');
    return MyChecklist.fromJson(payload);
  }

  @override
  Future<ChecklistItem> completeItem(
    String name, {
    double? value,
    String? note,
    ({String filename, Uint8List bytes})? photo,
  }) async {
    calls.add('complete:$name');
    lastValue = value;
    final items = <Map<String, dynamic>>[
      for (final raw in (payload['items'] as List).cast<Map>())
        raw['name'] == name
            ? {
                ...raw.cast<String, dynamic>(),
                'status': 'Done',
                'overdue': 0,
                'done_by_name': 'Me',
                'value': value,
                'can_undo': 1,
              }
            : raw.cast<String, dynamic>(),
    ];
    payload = {...payload, 'items': items, 'counts': null};
    return ChecklistItem.fromJson(items.firstWhere((i) => i['name'] == name));
  }
}

String _at(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}:00';

Map<String, dynamic> _payload() {
  final now = DateTime.now();
  return {
    'business_date': '2026-12-04',
    'location': 'Dokki',
    'locations': [
      {'location': 'Dokki', 'label': 'Dokki Branch'},
    ],
    'items': [
      {
        'name': 'late',
        'title': 'Clean the fridge',
        'frequency': 'Daily',
        'location': 'Dokki',
        'status': 'Pending',
        'overdue': 1,
        'due_at': _at(now.subtract(const Duration(hours: 1))),
        'response_type': 'Check',
        'can_complete': 1,
      },
      {
        'name': 'reading',
        'title': 'Freezer temperature',
        'frequency': 'Weekly',
        'location': 'Dokki',
        'status': 'Pending',
        'overdue': 0,
        'due_at': _at(now.add(const Duration(hours: 2))),
        'response_type': 'Reading',
        'reading_unit': '°C',
        'reading_min': -22,
        'reading_max': -16,
        'can_complete': 1,
      },
      {
        'name': 'done',
        'title': 'Mop the floor',
        'frequency': 'Daily',
        'location': 'Dokki',
        'status': 'Done',
        'done_by': 'mona@x',
        'done_by_name': 'Mona',
        'done_at': _at(now),
        'can_undo': 0,
      },
    ],
    'person_items': [
      {
        'name': 'mine',
        'title': 'Count the cash box',
        'frequency': 'Monthly',
        'assigned_user': 'me@x',
        'status': 'Pending',
        'can_complete': 1,
      },
    ],
    'counts': {'total': 4, 'done': 1, 'pending': 3, 'overdue': 1},
  };
}

Future<void> _pump(
  WidgetTester tester,
  _FakeRepo repo, {
  Locale locale = const Locale('en'),
}) async {
  tester.view.physicalSize = const Size(420, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [checklistsRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const ChecklistScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders pending, late, done and personal cards', (
    tester,
  ) async {
    final repo = _FakeRepo(_payload());
    await _pump(tester, repo);

    expect(find.text("Today's checklist"), findsOneWidget);
    expect(find.text('Dokki Branch'), findsWidgets);
    expect(find.text('1 / 4'), findsOneWidget);
    expect(find.text('1 late'), findsOneWidget);
    // Personal section on top.
    expect(find.text('For you'), findsOneWidget);
    expect(find.text('Count the cash box'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Count the cash box')).dy,
      lessThan(tester.getTopLeft(find.text('Clean the fridge')).dy),
    );
    // Late card flagged, done card shows who did it, frequency chips show.
    expect(find.text('Late'), findsOneWidget);
    expect(find.textContaining('Mona'), findsOneWidget);
    expect(find.text('Weekly'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    // A single location: no location chips.
    expect(find.byType(ChoiceChip), findsNothing);
    expect(repo.calls, ['mine:']);
  });

  testWidgets('tapping a pending card ticks it with one button', (
    tester,
  ) async {
    final repo = _FakeRepo(_payload());
    await _pump(tester, repo);

    await tester.tap(find.text('Clean the fridge'));
    await tester.pumpAndSettle();
    final done = find.byKey(const ValueKey('checklist-done'));
    expect(done, findsOneWidget);
    await tester.tap(done);
    await tester.pumpAndSettle();

    expect(repo.calls, contains('complete:late'));
    expect(find.byKey(const ValueKey('checklist-done')), findsNothing);
    expect(find.text('2 / 4'), findsOneWidget);
  });

  testWidgets('an out-of-range reading asks before saving', (tester) async {
    final repo = _FakeRepo(_payload());
    await _pump(tester, repo);

    await tester.tap(find.text('Freezer temperature'));
    await tester.pumpAndSettle();
    final done = find.byKey(const ValueKey('checklist-done'));
    // No reading yet: the button is disabled.
    expect(tester.widget<ButtonStyleButton>(done).onPressed, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('checklist-reading')),
      '-٥',
    );
    await tester.pumpAndSettle();
    expect(find.text('Outside the allowed range'), findsOneWidget);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(find.text('Reading out of range'), findsOneWidget);
    expect(repo.calls, isNot(contains('complete:reading')));

    await tester.tap(find.text('Save anyway'));
    await tester.pumpAndSettle();
    expect(repo.calls, contains('complete:reading'));
    expect(repo.lastValue, -5);
  });

  testWidgets('shows a friendly empty state', (tester) async {
    final repo = _FakeRepo({
      'locations': [],
      'items': [],
      'person_items': [],
    });
    await _pump(tester, repo);
    expect(find.text('Nothing to do right now'), findsOneWidget);
  });

  testWidgets('lays out in Arabic, right to left', (tester) async {
    final repo = _FakeRepo(_payload());
    await _pump(tester, repo, locale: const Locale('ar'));

    expect(find.text('مهام اليوم'), findsOneWidget);
    expect(find.text('لك أنت'), findsOneWidget);
    expect(find.text('متأخر'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('لك أنت'))),
      TextDirection.rtl,
    );
    expect(tester.takeException(), isNull);
  });
}
