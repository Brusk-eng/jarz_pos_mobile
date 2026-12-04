import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';

import '../../../core/localization/user_error_message.dart';
import '../models/checklist_models.dart';

/// Display mapping for the checklist API's raw values. The raw value is what
/// goes back to the server; these only decide what the reader sees.

const checklistGreen = Color(0xFF2E7D32);
const checklistRed = Color(0xFFC62828);
const checklistOrange = Color(0xFFEF6C00);

String checklistFrequencyLabel(AppLocalizations l10n, String frequency) =>
    switch (frequency) {
      ChecklistFrequency.daily => l10n.checklistFrequencyDaily,
      ChecklistFrequency.weekly => l10n.checklistFrequencyWeekly,
      ChecklistFrequency.monthly => l10n.checklistFrequencyMonthly,
      ChecklistFrequency.once => l10n.checklistFrequencyOnce,
      _ => frequency,
    };

String checklistWeekdayLabel(AppLocalizations l10n, String code) =>
    switch (code) {
      'Sat' => l10n.checklistDaySat,
      'Sun' => l10n.checklistDaySun,
      'Mon' => l10n.checklistDayMon,
      'Tue' => l10n.checklistDayTue,
      'Wed' => l10n.checklistDayWed,
      'Thu' => l10n.checklistDayThu,
      'Fri' => l10n.checklistDayFri,
      _ => code,
    };

String _listSeparator(AppLocalizations l10n) =>
    l10n.localeName.startsWith('ar') ? '، ' : ', ';

/// A clock time in the reader's language ("2:00 PM" / "٢:٠٠ م").
String checklistTimeText(AppLocalizations l10n, int hour, int minute) =>
    DateFormat.jm(l10n.localeName).format(DateTime(2000, 1, 1, hour, minute));

String checklistDateText(AppLocalizations l10n, DateTime date) =>
    DateFormat('d MMM', l10n.localeName).format(date);

/// "Every day · by 2:00 PM", "Every Saturday", "Monthly on day 5",
/// "Once on 12 Dec". Built on the device so it reads in the reader's
/// language; the server's own `schedule_label` is not localized.
String checklistScheduleLabel(
  AppLocalizations l10n,
  ChecklistTemplate template,
) {
  final String base;
  switch (template.frequency) {
    case ChecklistFrequency.daily:
      final days = template.weekdays;
      base = days.isEmpty || days.length == ChecklistWeekday.all.length
          ? l10n.checklistScheduleEveryDay
          : days
                .map((d) => checklistWeekdayLabel(l10n, d))
                .join(_listSeparator(l10n));
    case ChecklistFrequency.weekly:
      base = template.weekday == null
          ? l10n.checklistFrequencyWeekly
          : l10n.checklistScheduleWeekly(
              checklistWeekdayLabel(l10n, template.weekday!),
            );
    case ChecklistFrequency.monthly:
      base = template.monthDay == null
          ? l10n.checklistFrequencyMonthly
          : l10n.checklistScheduleMonthly(
              NumberFormat.decimalPattern(
                l10n.localeName,
              ).format(template.monthDay),
            );
    case ChecklistFrequency.once:
      base = template.onceDate == null
          ? l10n.checklistFrequencyOnce
          : l10n.checklistScheduleOnce(
              checklistDateText(l10n, template.onceDate!),
            );
    default:
      base = template.frequency;
  }
  final due = template.dueTime;
  if (due == null) return base;
  return '$base · ${l10n.checklistDueBy(checklistTimeText(l10n, due.hour, due.minute))}';
}

/// "By 2:00 PM" for a time today, "By Sat 2:00 PM" for another day, and
/// "By end of day" when the item is simply due before the day closes
/// (04:00 the next morning).
String checklistDueText(AppLocalizations l10n, DateTime dueAt, DateTime now) {
  if (dueAt.hour == checklistBusinessDayStartHour && dueAt.minute == 0) {
    final day = checklistBusinessDate(
      dueAt.subtract(const Duration(minutes: 1)),
    );
    if (day == checklistBusinessDate(now)) return l10n.checklistDueEndOfDay;
    return l10n.checklistDueBy(
      DateFormat('EEE d MMM', l10n.localeName).format(day),
    );
  }
  final time = checklistTimeText(l10n, dueAt.hour, dueAt.minute);
  if (checklistBusinessDate(dueAt) == checklistBusinessDate(now)) {
    return l10n.checklistDueBy(time);
  }
  return l10n.checklistDueBy(
    '${DateFormat('EEE d MMM', l10n.localeName).format(dueAt)} $time',
  );
}

/// "Done 9:40 AM" style stamp: the time when today, else date and time.
String checklistStampText(AppLocalizations l10n, DateTime at, DateTime now) {
  final time = checklistTimeText(l10n, at.hour, at.minute);
  if (checklistBusinessDate(at) == checklistBusinessDate(now)) return time;
  return '${checklistDateText(l10n, at)} $time';
}

/// "2 – 8 °C", "≥ 2 °C", "≤ 8 °C", or null without bounds.
String? checklistRangeText(
  AppLocalizations l10n, {
  double? min,
  double? max,
  String unit = '',
}) {
  final u = unit.isEmpty ? '' : ' $unit';
  if (min != null && max != null) {
    return '${checklistFormatNumber(min)} – ${checklistFormatNumber(max)}$u';
  }
  if (min != null) return '≥ ${checklistFormatNumber(min)}$u';
  if (max != null) return '≤ ${checklistFormatNumber(max)}$u';
  return null;
}

String checklistValueText(ChecklistItem item) {
  final v = item.value;
  if (v == null) return '';
  final unit = item.readingUnit.isEmpty ? '' : ' ${item.readingUnit}';
  return '${checklistFormatNumber(v)}$unit';
}

/// The server's refusal, in the reader's language. The rules the backend
/// enforces on a tick are recognised and shown as our own short sentence;
/// anything else follows the Task Board's rule (English UI shows the
/// server's sentence, Arabic UI goes through the shared presenter).
String checklistErrorMessage(BuildContext context, Object error) {
  final l10n = AppLocalizations.of(context);
  final server = detailedServerMessage(error);
  if (server != null) {
    final mapped = checklistMapServerRule(l10n, server);
    if (mapped != null) return mapped;
    if (l10n.localeName.startsWith('en') && server.length <= 240) {
      return server;
    }
  }
  return context.userErrorMessage(error);
}

@visibleForTesting
String? checklistMapServerRule(AppLocalizations l10n, String message) {
  final text = message.toLowerCase();
  if (text.contains('has closed') || text.contains('is closed')) {
    return l10n.checklistErrorClosed;
  }
  if (text.contains('already done')) {
    // "Already done by X": keep the name when the server gives one.
    final match = RegExp(
      r'already done by (.+?)\.?$',
      caseSensitive: false,
    ).firstMatch(message.trim());
    final who = match?.group(1)?.trim();
    return who == null || who.isEmpty
        ? l10n.checklistErrorAlreadyDone
        : l10n.checklistErrorAlreadyDoneBy(who);
  }
  if (text.contains('photo') &&
      (text.contains('required') || text.contains('needed'))) {
    return l10n.checklistErrorPhotoRequired;
  }
  if ((text.contains('value') || text.contains('reading')) &&
      (text.contains('required') || text.contains('numeric'))) {
    return l10n.checklistErrorReadingRequired;
  }
  if (text.contains('10 mb') || text.contains('too large')) {
    return l10n.tasksErrorFileTooLarge;
  }
  return null;
}
