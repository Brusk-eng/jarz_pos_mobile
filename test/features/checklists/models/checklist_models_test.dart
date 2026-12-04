// Checklist wire models and the pure helpers behind the screens: tolerant
// parsing of Frappe's shapes, the 04:00 business day, the compliance ranges,
// typed readings in Arabic digits, and where a push tap lands.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/constants/app_routes.dart';
import 'package:jarz_pos/src/features/approvals/models/pending_approvals.dart';
import 'package:jarz_pos/src/features/checklists/models/checklist_models.dart';
import 'package:jarz_pos/src/features/checklists/presentation/checklist_labels.dart';
import 'package:jarz_pos/src/features/checklists/presentation/widgets/checklist_photo.dart';
import 'package:jarz_pos/src/features/checklists/state/checklist_providers.dart';

void main() {
  group('ChecklistItem.fromJson', () {
    test('reads a done reading with Frappe shapes', () {
      final item = ChecklistItem.fromJson({
        'name': 'CHI-abc',
        'template': 'CHT-00001',
        'title': 'Freezer temperature',
        'instructions': '  Read the display  ',
        'frequency': 'Daily',
        'location': 'Dokki',
        'location_label': 'Dokki Branch',
        'assigned_user': null,
        'period_start': '2026-12-04',
        'period_end': '2026-12-04',
        'due_at': '2026-12-04 14:00:00',
        'closes_at': '2026-12-05 04:00:00',
        'status': 'Done',
        'overdue': 0,
        'response_type': 'Reading',
        'reading_unit': '°C',
        'reading_min': '-22',
        'reading_max': -16,
        'photo_required': '1',
        'value': '-12.5',
        'out_of_range': 1,
        'note': '',
        'photo_url': '/private/files/x.jpg',
        'done_by': 'mona@x',
        'done_by_name': 'Mona',
        'done_at': '2026-12-04 13:10:05.123456',
        'late': 0,
        'can_complete': 0,
        'can_undo': true,
      });
      expect(item.isDone, isTrue);
      expect(item.isReading, isTrue);
      expect(item.instructions, 'Read the display');
      expect(item.readingMin, -22);
      expect(item.readingMax, -16);
      expect(item.value, -12.5);
      expect(item.outOfRange, isTrue);
      expect(item.photoRequired, isTrue);
      expect(item.hasPhoto, isTrue);
      expect(item.dueAt, DateTime(2026, 12, 4, 14));
      expect(item.closesAt, DateTime(2026, 12, 5, 4));
      expect(item.doneAt?.minute, 10);
      expect(item.canUndo, isTrue);
      expect(item.canComplete, isFalse);
      expect(item.locationDisplay, 'Dokki Branch');
      expect(item.isPersonItem, isFalse);
      expect(item.readingOutOfRange(-18), isFalse);
      expect(item.readingOutOfRange(-10), isTrue);
    });

    test('survives an almost empty row', () {
      final item = ChecklistItem.fromJson({'name': 'CHI-1'});
      expect(item.title, '');
      expect(item.status, ChecklistStatus.pending);
      expect(item.responseType, ChecklistResponseType.check);
      expect(item.dueAt, isNull);
      expect(item.value, isNull);
      expect(item.hasPhoto, isFalse);
      expect(item.hasRange, isFalse);
    });

    test('a person item has a user and no location', () {
      final item = ChecklistItem.fromJson({
        'name': 'CHI-2',
        'assigned_user': 'ali@x',
        'location': '',
      });
      expect(item.isPersonItem, isTrue);
    });
  });

  group('MyChecklist', () {
    test('uses server counts, else counts the lists', () {
      final withCounts = MyChecklist.fromJson({
        'location': 'Dokki',
        'locations': [
          {'location': 'Dokki', 'label': 'Dokki Branch'},
          {'location': 'Factory', 'label': ''},
        ],
        'items': [
          {'name': 'a', 'status': 'Pending', 'overdue': 1},
          {'name': 'b', 'status': 'Done'},
        ],
        'person_items': [
          {'name': 'c', 'status': 'Pending'},
        ],
        'counts': {'total': 9, 'done': 4, 'pending': 5, 'overdue': 2},
      });
      expect(withCounts.counts.total, 9);
      expect(withCounts.counts.done, 4);
      expect(withCounts.locationLabel, 'Dokki Branch');
      expect(withCounts.locations.last.display, 'Factory');

      final derived = MyChecklist.fromJson({
        'items': [
          {'name': 'a', 'status': 'Pending', 'overdue': 1},
          {'name': 'b', 'status': 'Done'},
        ],
        'person_items': [
          {'name': 'c', 'status': 'Pending'},
        ],
      });
      expect(derived.counts.total, 3);
      expect(derived.counts.done, 1);
      expect(derived.counts.pending, 2);
      expect(derived.counts.overdue, 1);
      expect(derived.locationLabel, isNull);
    });

    test('replaceItem swaps the item and recounts', () {
      final list = MyChecklist.fromJson({
        'items': [
          {'name': 'a', 'status': 'Pending'},
          {'name': 'b', 'status': 'Pending'},
        ],
      });
      final next = list.replaceItem(
        ChecklistItem.fromJson({'name': 'a', 'status': 'Done', 'title': 'A'}),
      );
      expect(next.items.first.isDone, isTrue);
      expect(next.counts.done, 1);
      expect(next.counts.total, 2);
    });
  });

  test('ChecklistContext reads flags, locations and users', () {
    final ctx = ChecklistContext.fromJson({
      'business_date': '2026-12-04',
      'can_manage': 1,
      'is_manager': 0,
      'my_locations': [
        {'location': 'Dokki', 'label': 'Dokki Branch'},
      ],
      'manage_locations': [
        {'location': 'Factory', 'label': 'Factory', 'is_factory': 1},
        {'location': '', 'label': 'dropped'},
      ],
      'manage_users': [
        {'user': 'ali@x', 'full_name': 'Ali'},
        {'user': '', 'full_name': 'dropped'},
      ],
    });
    expect(ctx.canManage, isTrue);
    expect(ctx.isManager, isFalse);
    expect(ctx.businessDate, DateTime(2026, 12, 4));
    expect(ctx.manageLocations, hasLength(1));
    expect(ctx.manageLocations.single.isFactory, isTrue);
    expect(ctx.manageUsers.single.display, 'Ali');
    expect(ctx.labelFor('Dokki'), 'Dokki Branch');
    expect(ctx.labelFor('Unknown'), 'Unknown');
    expect(ctx.userLabel('ali@x'), 'Ali');
  });

  group('ChecklistTemplate', () {
    test('reads lists as strings or child rows, and a Frappe time', () {
      final t = ChecklistTemplate.fromJson({
        'name': 'CHT-00001',
        'title': 'Clean fridge',
        'frequency': 'Daily',
        'weekdays': 'mon, Sat ,xyz',
        'due_time': '9:30:00',
        'target_type': 'Location',
        'locations': [
          {'location': 'Dokki'},
          'Nasr City',
          'Dokki',
        ],
        'users': [],
        'response_type': 'Check',
        'photo_required': 1,
        'active': 0,
      });
      expect(t.weekdays, ['Sat', 'Mon']);
      expect(t.dueTime, (hour: 9, minute: 30));
      expect(t.locations, ['Dokki', 'Nasr City']);
      expect(t.photoRequired, isTrue);
      expect(t.active, isFalse);
    });

    test('active defaults to true when missing', () {
      expect(ChecklistTemplate.fromJson({'title': 'x'}).active, isTrue);
    });

    test('save payload carries only the fields in use', () {
      final weekly = ChecklistTemplate(
        name: 'CHT-1',
        title: '  Deep clean freezer ',
        frequency: ChecklistFrequency.weekly,
        weekdays: const ['Mon'],
        weekday: 'Fri',
        monthDay: 5,
        dueTime: (hour: 1, minute: 0),
        targetType: ChecklistTargetType.location,
        locations: const ['Dokki'],
        users: const ['ali@x'],
        responseType: ChecklistResponseType.check,
        readingUnit: '°C',
        readingMin: 1,
      ).toSaveJson();
      expect(weekly['name'], 'CHT-1');
      expect(weekly['title'], 'Deep clean freezer');
      expect(weekly['weekdays'], '');
      expect(weekly['weekday'], 'Fri');
      expect(weekly['month_day'], isNull);
      expect(weekly['due_time'], '01:00:00');
      expect(weekly['locations'], ['Dokki']);
      expect(weekly['users'], isEmpty);
      expect(weekly['reading_unit'], '');
      expect(weekly['reading_min'], isNull);

      final reading = ChecklistTemplate(
        title: 'Fridge',
        frequency: ChecklistFrequency.once,
        onceDate: DateTime(2026, 12, 9),
        targetType: ChecklistTargetType.person,
        users: const ['ali@x'],
        responseType: ChecklistResponseType.reading,
        readingUnit: '°C',
        readingMin: 2,
        readingMax: 8,
      ).toSaveJson();
      expect(reading.containsKey('name'), isFalse);
      expect(reading['once_date'], '2026-12-09');
      expect(reading['users'], ['ali@x']);
      expect(reading['locations'], isEmpty);
      expect(reading['reading_min'], 2);
      expect(reading['reading_max'], 8);
      expect(reading['due_time'], isNull);
    });
  });

  test('ComplianceLocation rate is the server fraction, null when uncounted', () {
    expect(ComplianceLocation.fromJson({'rate': 0.75}).rate, 0.75);
    expect(ComplianceLocation.fromJson({'rate': '0'}).rate, 0);
    // An older percent shape is scaled, never shown as 8000 %.
    expect(ComplianceLocation.fromJson({'rate': 80}).rate, closeTo(0.8, 1e-9));
    // Null stays null: "nothing to count yet" is not 0 %.
    expect(
      ComplianceLocation.fromJson({'total': 4, 'done': 1, 'rate': null}).rate,
      isNull,
    );
    expect(ComplianceLocation.fromJson({}).rate, isNull);
    final report = ComplianceReport.fromJson({
      'from_date': '2026-11-28',
      'to_date': '2026-12-04',
      'locations': [
        {'location': 'Dokki', 'label': 'Dokki Branch', 'missed': '2'},
      ],
      'problems': [
        {'name': 'p1', 'status': 'Missed'},
      ],
    });
    expect(report.locations.single.missed, 2);
    expect(report.problems.single.isMissed, isTrue);
    expect(report.items, isEmpty);
  });

  group('business day and ranges', () {
    test('a day runs 04:00 to 04:00', () {
      expect(
        checklistBusinessDate(DateTime(2026, 12, 5, 1, 30)),
        DateTime(2026, 12, 4),
      );
      expect(
        checklistBusinessDate(DateTime(2026, 12, 5, 3, 59)),
        DateTime(2026, 12, 4),
      );
      expect(
        checklistBusinessDate(DateTime(2026, 12, 5, 4)),
        DateTime(2026, 12, 5),
      );
    });

    test('presets end on the business date, inclusive', () {
      final day = DateTime(2026, 12, 4);
      final today = checklistRangeFor(ChecklistRangePreset.today, day);
      expect(today.from, day);
      expect(today.to, day);
      final week = checklistRangeFor(ChecklistRangePreset.week, day);
      expect(week.from, DateTime(2026, 11, 28));
      final month = checklistRangeFor(ChecklistRangePreset.month, day);
      expect(month.from, DateTime(2026, 11, 5));
      final query = ComplianceQuery(from: week.from, to: week.to);
      expect(query.isSingleDay, isFalse);
      expect(query.toParams(), {
        'from_date': '2026-11-28',
        'to_date': '2026-12-04',
      });
      expect(
        ComplianceQuery(from: day, to: day, location: 'Dokki'),
        ComplianceQuery(from: day, to: day, location: 'Dokki'),
      );
    });

    test('weekday codes follow the Saturday week', () {
      expect(ChecklistWeekday.fromDateTime(DateTime(2026, 12, 5)), 'Sat');
      expect(ChecklistWeekday.fromDateTime(DateTime(2026, 12, 4)), 'Fri');
    });
  });

  group('parsing input', () {
    test('Frappe times', () {
      expect(checklistParseTime('14:05:00'), (hour: 14, minute: 5));
      expect(checklistParseTime('0:30:00.000000'), (hour: 0, minute: 30));
      expect(checklistParseTime('1 day, 2:00:00'), (hour: 2, minute: 0));
      expect(checklistParseTime(''), isNull);
      expect(checklistParseTime('25:00'), isNull);
      expect(checklistParseTime(null), isNull);
    });

    test('readings typed on an Arabic keyboard', () {
      expect(checklistParseReading('٤٫٥'), 4.5);
      expect(checklistParseReading('−١٨'), -18);
      expect(checklistParseReading(' 3,2 '), 3.2);
      expect(checklistParseReading('-18'), -18);
      expect(checklistParseReading(''), isNull);
      expect(checklistParseReading('abc'), isNull);
    });

    test('range checks treat a blank bound as open', () {
      expect(checklistIsOutOfRange(5, 2, 8), isFalse);
      expect(checklistIsOutOfRange(9, 2, 8), isTrue);
      expect(checklistIsOutOfRange(-30, null, -16), isFalse);
      expect(checklistIsOutOfRange(1, 2, null), isTrue);
      expect(checklistIsOutOfRange(100, null, null), isFalse);
    });

    test('numbers print without noise', () {
      expect(checklistFormatNumber(4), '4');
      expect(checklistFormatNumber(-18.0), '-18');
      expect(checklistFormatNumber(3.25), '3.25');
      expect(checklistFormatNumber(3.1), '3.1');
    });

    test('photo file names end in an accepted image type', () {
      expect(checklistPhotoFilename('IMG_1.JPG'), 'IMG_1.JPG');
      expect(checklistPhotoFilename('scaled_123'), 'checkpoint.jpg');
      expect(checklistPhotoFilename('shot.gif'), 'checkpoint.jpg');
    });
  });

  group('push routing', () {
    test('staff reminders open the list, problems open compliance', () {
      expect(
        checklistRouteForPush({'event': 'due_soon'}),
        AppRoutes.checklist,
      );
      for (final e in ['overdue', 'missed', 'out_of_range']) {
        expect(
          checklistRouteForPush({'event': e}),
          AppRoutes.checklistCompliance,
        );
      }
      // The Android tray entry forwards `kind`, not `event`.
      expect(
        checklistRouteForPush({'kind': 'missed'}),
        AppRoutes.checklistCompliance,
      );
      expect(checklistRouteForPush({}), AppRoutes.checklist);
    });
  });

  test('the approvals queue key is known', () {
    final parsed = PendingApprovals.fromJson({
      'eligible': true,
      'queues': [
        {'key': 'checklist_due', 'count': 3},
      ],
    });
    expect(parsed.waiting.single.key, PendingApprovalKeys.checklistDue);
  });

  group('server refusals', () {
    final en = lookupAppLocalizations(const Locale('en'));
    final ar = lookupAppLocalizations(const Locale('ar'));

    test('are mapped to short sentences', () {
      expect(
        checklistMapServerRule(en, 'This checkpoint has closed'),
        en.checklistErrorClosed,
      );
      expect(
        checklistMapServerRule(ar, 'Already done by Mona Ali'),
        ar.checklistErrorAlreadyDoneBy('Mona Ali'),
      );
      expect(
        checklistMapServerRule(en, 'A photo is required'),
        en.checklistErrorPhotoRequired,
      );
      expect(
        checklistMapServerRule(en, 'Reading value is required'),
        en.checklistErrorReadingRequired,
      );
      expect(checklistMapServerRule(en, 'Something else'), isNull);
    });
  });
}
