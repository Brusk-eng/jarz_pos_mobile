// The schedule and due-time labels the checklist screens print, in both
// languages. Built on the device because the server's label is English only.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/checklists/models/checklist_models.dart';
import 'package:jarz_pos/src/features/checklists/presentation/checklist_labels.dart';

/// intl prints a narrow no-break space before AM/PM on newer CLDR data.
String _norm(String s) => s.replaceAll(RegExp('[\u202f\u00a0]'), ' ');

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final ar = lookupAppLocalizations(const Locale('ar'));

  setUpAll(() async {
    await initializeDateFormatting('en');
    await initializeDateFormatting('ar');
  });

  group('checklistScheduleLabel', () {
    test('daily: every day when no days or all days are picked', () {
      expect(
        checklistScheduleLabel(en, const ChecklistTemplate()),
        'Every day',
      );
      expect(
        checklistScheduleLabel(
          en,
          const ChecklistTemplate(weekdays: ChecklistWeekday.all),
        ),
        'Every day',
      );
      expect(
        checklistScheduleLabel(ar, const ChecklistTemplate()),
        'كل يوم',
      );
    });

    test('daily on some days lists them in the reader language', () {
      const t = ChecklistTemplate(weekdays: ['Sat', 'Tue']);
      expect(checklistScheduleLabel(en, t), 'Saturday, Tuesday');
      expect(checklistScheduleLabel(ar, t), 'السبت، الثلاثاء');
    });

    test('weekly, monthly and once', () {
      expect(
        checklistScheduleLabel(
          en,
          const ChecklistTemplate(
            frequency: ChecklistFrequency.weekly,
            weekday: 'Fri',
          ),
        ),
        'Every Friday',
      );
      expect(
        checklistScheduleLabel(
          ar,
          const ChecklistTemplate(
            frequency: ChecklistFrequency.weekly,
            weekday: 'Fri',
          ),
        ),
        'كل الجمعة',
      );
      expect(
        checklistScheduleLabel(
          en,
          const ChecklistTemplate(
            frequency: ChecklistFrequency.monthly,
            monthDay: 5,
          ),
        ),
        'Monthly, day 5',
      );
      expect(
        checklistScheduleLabel(
          en,
          ChecklistTemplate(
            frequency: ChecklistFrequency.once,
            onceDate: DateTime(2026, 12, 9),
          ),
        ),
        'Once, 9 Dec',
      );
      // Missing detail falls back to the bare frequency, never a crash.
      expect(
        checklistScheduleLabel(
          en,
          const ChecklistTemplate(frequency: ChecklistFrequency.monthly),
        ),
        'Monthly',
      );
    });

    test('a due time is appended', () {
      expect(
        _norm(
          checklistScheduleLabel(
            en,
            const ChecklistTemplate(dueTime: (hour: 14, minute: 0)),
          ),
        ),
        'Every day · By 2:00 PM',
      );
      expect(
        checklistScheduleLabel(
          ar,
          const ChecklistTemplate(dueTime: (hour: 14, minute: 0)),
        ),
        startsWith('كل يوم · قبل '),
      );
    });
  });

  group('checklistDueText', () {
    final now = DateTime(2026, 12, 4, 10);

    test('today shows the time only', () {
      expect(
        _norm(checklistDueText(en, DateTime(2026, 12, 4, 14), now)),
        'By 2:00 PM',
      );
      // 01:00 after midnight still belongs to today's business day.
      expect(
        _norm(checklistDueText(en, DateTime(2026, 12, 5, 1), now)),
        'By 1:00 AM',
      );
    });

    test('the 04:00 close reads as end of day', () {
      expect(
        checklistDueText(en, DateTime(2026, 12, 5, 4), now),
        'By end of day',
      );
      expect(
        checklistDueText(ar, DateTime(2026, 12, 5, 4), now),
        'قبل آخر اليوم',
      );
    });

    test('another day names the day', () {
      expect(
        _norm(checklistDueText(en, DateTime(2026, 12, 6, 14), now)),
        'By Sun 6 Dec 2:00 PM',
      );
    });
  });

  test('range text', () {
    expect(checklistRangeText(en, min: 2, max: 8, unit: '°C'), '2 – 8 °C');
    expect(checklistRangeText(en, max: -16, unit: '°C'), '≤ -16 °C');
    expect(checklistRangeText(en, min: 1), '≥ 1');
    expect(checklistRangeText(en), isNull);
  });
}
