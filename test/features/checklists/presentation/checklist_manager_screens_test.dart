// The manager checklist screens: both trust `can_manage` from the server,
// templates group by location, and compliance shows a card per location and
// the problems list.
library;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/checklists/data/checklists_repository.dart';
import 'package:jarz_pos/src/features/checklists/models/checklist_models.dart';
import 'package:jarz_pos/src/features/checklists/presentation/checklist_compliance_screen.dart';
import 'package:jarz_pos/src/features/checklists/presentation/checklist_manage_screen.dart';

class _FakeRepo extends ChecklistsRepository {
  final bool canManage;
  final List<String> calls = [];
  _FakeRepo({this.canManage = true}) : super(Dio());

  @override
  Future<ChecklistContext> fetchContext() async => ChecklistContext.fromJson({
    'business_date': '2026-12-04',
    'can_manage': canManage ? 1 : 0,
    'manage_locations': [
      {'location': 'Dokki', 'label': 'Dokki Branch'},
      {'location': 'Factory', 'label': 'Factory', 'is_factory': 1},
    ],
    'manage_users': [
      {'user': 'ali@x', 'full_name': 'Ali'},
    ],
  });

  @override
  Future<List<ChecklistTemplate>> listTemplates({
    String? location,
    bool includeInactive = true,
  }) async {
    calls.add('templates');
    return [
      ChecklistTemplate.fromJson({
        'name': 'CHT-1',
        'title': 'Clean fridge',
        'frequency': 'Daily',
        'locations': ['Dokki', 'Factory'],
        'active': 1,
      }),
      ChecklistTemplate.fromJson({
        'name': 'CHT-2',
        'title': 'Freezer reading',
        'frequency': 'Weekly',
        'weekday': 'Sat',
        'response_type': 'Reading',
        'locations': [
          {'location': 'Factory'},
        ],
        'active': 0,
      }),
      ChecklistTemplate.fromJson({
        'name': 'CHT-3',
        'title': 'Monthly cash count',
        'frequency': 'Monthly',
        'month_day': 1,
        'target_type': 'Person',
        'users': ['ali@x'],
      }),
    ];
  }

  @override
  Future<ComplianceReport> fetchCompliance(ComplianceQuery query) async {
    calls.add('compliance:${query.toParams()['from_date']}');
    return ComplianceReport.fromJson({
      'locations': [
        {
          'location': 'Dokki',
          'label': 'Dokki Branch',
          'total': 10,
          'done': 8,
          'late': 1,
          'missed': 2,
          'out_of_range': 1,
          'rate': 0.8,
        },
      ],
      'problems': [
        {
          'name': 'p1',
          'title': 'Freezer reading',
          'status': 'Done',
          'location_label': 'Dokki Branch',
          'value': -5,
          'reading_unit': '°C',
          'out_of_range': 1,
          'done_by_name': 'Mona',
        },
        {
          'name': 'p2',
          'title': 'Clean fridge',
          'status': 'Missed',
          'location_label': 'Dokki Branch',
        },
      ],
      'items': [],
    });
  }
}

Future<void> _pump(WidgetTester tester, _FakeRepo repo, Widget home) async {
  tester.view.physicalSize = const Size(420, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [checklistsRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        locale: const Locale('en'),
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
  testWidgets('manage: refuses without can_manage', (tester) async {
    final repo = _FakeRepo(canManage: false);
    await _pump(tester, repo, const ChecklistManageScreen());
    expect(
      find.text('This screen is for managers and line managers.'),
      findsOneWidget,
    );
    expect(find.text('New checkpoint'), findsNothing);
    expect(repo.calls, isEmpty);
  });

  testWidgets('manage: groups templates by location, people apart', (
    tester,
  ) async {
    final repo = _FakeRepo();
    await _pump(tester, repo, const ChecklistManageScreen());
    expect(find.text('New checkpoint'), findsOneWidget);
    expect(find.text('Dokki Branch'), findsOneWidget);
    expect(find.text('Factory'), findsOneWidget);
    expect(find.text('People'), findsOneWidget);
    // On two branches, so listed under each.
    expect(find.text('Clean fridge'), findsNWidgets(2));
    expect(find.text('Monthly cash count'), findsOneWidget);
    expect(find.textContaining('Every Saturday'), findsOneWidget);
    expect(find.byType(Switch), findsNWidgets(4));

    // The form opens from the FAB.
    await tester.tap(find.text('New checkpoint'));
    await tester.pumpAndSettle();
    expect(find.text('What to do'), findsOneWidget);
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    expect(find.text('Write what needs doing.'), findsOneWidget);
  });

  testWidgets('compliance: location card and problems', (tester) async {
    final repo = _FakeRepo();
    await _pump(tester, repo, const ChecklistComplianceScreen());
    expect(repo.calls, ['compliance:2026-12-04']);
    expect(find.text('Dokki Branch'), findsWidgets);
    expect(find.text('80%'), findsOneWidget);
    expect(find.text('8 of 10 done'), findsOneWidget);
    expect(find.text('2 missed'), findsOneWidget);
    expect(find.text('Problems'), findsOneWidget);
    expect(find.text('Freezer reading'), findsOneWidget);
    expect(find.textContaining('-5 °C'), findsOneWidget);

    await tester.tap(find.text('7 days'));
    await tester.pumpAndSettle();
    expect(repo.calls.last, 'compliance:2026-11-28');
    expect(tester.takeException(), isNull);
  });
}
