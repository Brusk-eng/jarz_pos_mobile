/// Wire models for recurring checklists (`jarz_pos.api.checklists`).
///
/// Hand-written like the Task Board models (and reusing their tolerant
/// parsers): Frappe sends a Check as `0`/`1`, a Float as a string on some
/// paths, a Time as `H:MM:SS`, and a missing value as `null`. Every model
/// accepts all of those instead of trusting one shape.
library;

import '../../tasks/models/task_models.dart';

// ── Raw API values (localized only at display) ──────────────────────────

abstract final class ChecklistFrequency {
  static const daily = 'Daily';
  static const weekly = 'Weekly';
  static const monthly = 'Monthly';
  static const once = 'Once';

  static const all = [daily, weekly, monthly, once];
}

abstract final class ChecklistStatus {
  static const pending = 'Pending';
  static const done = 'Done';
  static const missed = 'Missed';
}

abstract final class ChecklistResponseType {
  static const check = 'Check';
  static const reading = 'Reading';
}

abstract final class ChecklistTargetType {
  static const location = 'Location';
  static const person = 'Person';
}

/// The weekday codes the server stores, in the business week's order
/// (Saturday first).
abstract final class ChecklistWeekday {
  static const all = ['Sat', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri'];

  /// The code for a Dart [DateTime.weekday] (1 = Monday ... 7 = Sunday).
  static String fromDateTime(DateTime date) => switch (date.weekday) {
    DateTime.saturday => 'Sat',
    DateTime.sunday => 'Sun',
    DateTime.monday => 'Mon',
    DateTime.tuesday => 'Tue',
    DateTime.wednesday => 'Wed',
    DateTime.thursday => 'Thu',
    _ => 'Fri',
  };

  /// `"Sat, mon ,Tue"` → `['Sat', 'Mon', 'Tue']`, in week order, unknown
  /// codes dropped.
  static List<String> parseList(dynamic value) {
    final raw = value is List
        ? value.map((e) => e.toString())
        : taskParseString(value).split(',');
    final wanted = raw
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty)
        .toSet();
    return all.where((d) => wanted.contains(d.toLowerCase())).toList();
  }

  static String? normalize(dynamic value) {
    final list = parseList(value);
    return list.isEmpty ? null : list.first;
  }
}

/// A day starts at 04:00: the branches close around 00:30, so work done at
/// 01:00 still belongs to the day before. Mirrors the server's
/// `BUSINESS_DAY_START_HOUR`.
const int checklistBusinessDayStartHour = 4;

/// The business date [now] falls in (date only, local).
DateTime checklistBusinessDate(DateTime now) {
  final shifted = now.subtract(
    const Duration(hours: checklistBusinessDayStartHour),
  );
  return DateTime(shifted.year, shifted.month, shifted.day);
}

/// The compliance screen's quick ranges.
enum ChecklistRangePreset { today, week, month }

/// `(from, to)` for a preset ending on [businessDate], both inclusive:
/// today only, the last 7 days, the last 30 days.
({DateTime from, DateTime to}) checklistRangeFor(
  ChecklistRangePreset preset,
  DateTime businessDate,
) {
  final to = DateTime(businessDate.year, businessDate.month, businessDate.day);
  final days = switch (preset) {
    ChecklistRangePreset.today => 0,
    ChecklistRangePreset.week => 6,
    ChecklistRangePreset.month => 29,
  };
  return (from: DateTime(to.year, to.month, to.day - days), to: to);
}

/// A Frappe Time (`14:00:00`, `9:30`, `0:30:00.000000`) as `(hour, minute)`.
({int hour, int minute})? checklistParseTime(dynamic value) {
  final text = taskParseNullableString(value);
  if (text == null) return null;
  // A timedelta past a day prints as "1 day, 2:00:00"; keep the clock part.
  final clock = text.split(',').last.trim().split(' ').last;
  final parts = clock.split(':');
  if (parts.length < 2) return null;
  final hour = int.tryParse(parts[0].trim());
  final minute = int.tryParse(parts[1].trim());
  if (hour == null || minute == null) return null;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return (hour: hour, minute: minute);
}

/// `HH:MM:SS` for the API.
String checklistFormatApiTime(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}:00';

/// A typed reading, tolerant of what a phone keyboard in Egypt produces:
/// Arabic-Indic digits, the Arabic decimal separator, a comma for a point,
/// and the Arabic minus. Null when it is not a number.
double? checklistParseReading(String? input) {
  if (input == null) return null;
  final buffer = StringBuffer();
  for (final rune in input.trim().runes) {
    if (rune >= 0x0660 && rune <= 0x0669) {
      buffer.writeCharCode(0x30 + rune - 0x0660); // ٠-٩
    } else if (rune >= 0x06F0 && rune <= 0x06F9) {
      buffer.writeCharCode(0x30 + rune - 0x06F0); // ۰-۹ (Persian)
    } else if (rune == 0x066B || rune == 0x2C) {
      buffer.write('.'); // ٫ or ,
    } else if (rune == 0x2212 || rune == 0x2013) {
      buffer.write('-'); // − or –
    } else if (rune == 0x20 || rune == 0x066C) {
      continue; // spaces and the Arabic thousands mark
    } else {
      buffer.writeCharCode(rune);
    }
  }
  final text = buffer.toString();
  if (text.isEmpty) return null;
  final value = double.tryParse(text);
  if (value == null || value.isNaN || value.isInfinite) return null;
  return value;
}

/// Whether [value] lies outside `[min, max]`; a blank bound is open.
bool checklistIsOutOfRange(double value, double? min, double? max) {
  if (min != null && value < min) return true;
  if (max != null && value > max) return true;
  return false;
}

/// A whole number without its `.0`, otherwise up to two decimals.
String checklistFormatNumber(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  var text = value.toStringAsFixed(2);
  while (text.endsWith('0')) {
    text = text.substring(0, text.length - 1);
  }
  return text;
}

List<String> _stringOrFieldList(dynamic value, String field) {
  if (value is! List) return const [];
  final out = <String>[];
  for (final e in value) {
    final text = e is Map
        ? taskParseNullableString(e[field])
        : taskParseNullableString(e);
    if (text != null && !out.contains(text)) out.add(text);
  }
  return out;
}

// ── Models ──────────────────────────────────────────────────────────────

class ChecklistLocationRef {
  final String location;
  final String label;
  final bool isFactory;

  const ChecklistLocationRef({
    required this.location,
    required this.label,
    this.isFactory = false,
  });

  String get display => label.isNotEmpty ? label : location;

  factory ChecklistLocationRef.fromJson(Map<String, dynamic> json) =>
      ChecklistLocationRef(
        location: taskParseString(json['location']),
        label: taskParseString(json['label']),
        isFactory: taskParseBool(json['is_factory']),
      );

  static List<ChecklistLocationRef> listFrom(dynamic value) => taskAsMapList(
    value,
  ).map(ChecklistLocationRef.fromJson).where((l) => l.location.isNotEmpty).toList();
}

class ChecklistUserRef {
  final String user;
  final String fullName;

  const ChecklistUserRef({required this.user, this.fullName = ''});

  String get display => fullName.isNotEmpty ? fullName : user;

  factory ChecklistUserRef.fromJson(Map<String, dynamic> json) =>
      ChecklistUserRef(
        user: taskParseString(json['user']),
        fullName: taskParseString(json['full_name']),
      );
}

/// `get_checklist_context`: who the caller is and what they may manage.
class ChecklistContext {
  final DateTime? businessDate;
  final DateTime? now;
  final bool canManage;
  final bool isManager;
  final List<ChecklistLocationRef> myLocations;
  final List<ChecklistLocationRef> manageLocations;
  final List<ChecklistUserRef> manageUsers;

  const ChecklistContext({
    this.businessDate,
    this.now,
    this.canManage = false,
    this.isManager = false,
    this.myLocations = const [],
    this.manageLocations = const [],
    this.manageUsers = const [],
  });

  /// The label to show for a location code, from either list.
  String labelFor(String location) {
    for (final l in [...manageLocations, ...myLocations]) {
      if (l.location == location) return l.display;
    }
    return location;
  }

  String userLabel(String user) {
    for (final u in manageUsers) {
      if (u.user == user) return u.display;
    }
    return user;
  }

  factory ChecklistContext.fromJson(Map<String, dynamic> json) =>
      ChecklistContext(
        businessDate: taskParseDate(json['business_date']),
        now: taskParseDate(json['now']),
        canManage: taskParseBool(json['can_manage']),
        isManager: taskParseBool(json['is_manager']),
        myLocations: ChecklistLocationRef.listFrom(json['my_locations']),
        manageLocations: ChecklistLocationRef.listFrom(json['manage_locations']),
        manageUsers: taskAsMapList(json['manage_users'])
            .map(ChecklistUserRef.fromJson)
            .where((u) => u.user.isNotEmpty)
            .toList(),
      );
}

/// One occurrence of a checkpoint (`Jarz Checklist Item`).
class ChecklistItem {
  final String name;
  final String template;
  final String title;
  final String instructions;
  final String frequency;
  final String? location;
  final String locationLabel;
  final String? assignedUser;
  final DateTime? periodStart;
  final DateTime? periodEnd;
  final DateTime? dueAt;
  final DateTime? closesAt;
  final String status;
  final bool overdue;
  final String responseType;
  final String readingUnit;
  final double? readingMin;
  final double? readingMax;
  final bool photoRequired;
  final double? value;
  final bool outOfRange;
  final String note;
  final String? photoUrl;
  final String? doneBy;
  final String doneByName;
  final DateTime? doneAt;
  final bool late;
  final bool canComplete;
  final bool canUndo;

  const ChecklistItem({
    required this.name,
    this.template = '',
    required this.title,
    this.instructions = '',
    this.frequency = ChecklistFrequency.daily,
    this.location,
    this.locationLabel = '',
    this.assignedUser,
    this.periodStart,
    this.periodEnd,
    this.dueAt,
    this.closesAt,
    this.status = ChecklistStatus.pending,
    this.overdue = false,
    this.responseType = ChecklistResponseType.check,
    this.readingUnit = '',
    this.readingMin,
    this.readingMax,
    this.photoRequired = false,
    this.value,
    this.outOfRange = false,
    this.note = '',
    this.photoUrl,
    this.doneBy,
    this.doneByName = '',
    this.doneAt,
    this.late = false,
    this.canComplete = false,
    this.canUndo = false,
  });

  bool get isPending => status == ChecklistStatus.pending;
  bool get isDone => status == ChecklistStatus.done;
  bool get isMissed => status == ChecklistStatus.missed;
  bool get isReading => responseType == ChecklistResponseType.reading;
  bool get hasPhoto => photoUrl != null;
  bool get hasRange => readingMin != null || readingMax != null;
  bool get isPersonItem => assignedUser != null && location == null;

  String get doneByDisplay =>
      doneByName.isNotEmpty ? doneByName : (doneBy ?? '');

  String get locationDisplay =>
      locationLabel.isNotEmpty ? locationLabel : (location ?? '');

  /// Whether a typed reading would be flagged by the server.
  bool readingOutOfRange(double reading) =>
      checklistIsOutOfRange(reading, readingMin, readingMax);

  factory ChecklistItem.fromJson(Map<String, dynamic> json) {
    final responseType = taskParseString(
      json['response_type'],
      fallback: ChecklistResponseType.check,
    );
    return ChecklistItem(
      name: taskParseString(json['name']),
      template: taskParseString(json['template']),
      title: taskParseString(json['title']),
      instructions: taskParseString(json['instructions']).trim(),
      frequency: taskParseString(
        json['frequency'],
        fallback: ChecklistFrequency.daily,
      ),
      location: taskParseNullableString(json['location']),
      locationLabel: taskParseString(json['location_label']),
      assignedUser: taskParseNullableString(json['assigned_user']),
      periodStart: taskParseDate(json['period_start']),
      periodEnd: taskParseDate(json['period_end']),
      dueAt: taskParseDate(json['due_at']),
      closesAt: taskParseDate(json['closes_at']),
      status: taskParseString(json['status'], fallback: ChecklistStatus.pending),
      overdue: taskParseBool(json['overdue']),
      responseType: responseType.isEmpty
          ? ChecklistResponseType.check
          : responseType,
      readingUnit: taskParseString(json['reading_unit']).trim(),
      readingMin: taskParseNullableDouble(json['reading_min']),
      readingMax: taskParseNullableDouble(json['reading_max']),
      photoRequired: taskParseBool(json['photo_required']),
      value: taskParseNullableDouble(json['value']),
      outOfRange: taskParseBool(json['out_of_range']),
      note: taskParseString(json['note']).trim(),
      photoUrl: taskParseNullableString(json['photo_url']),
      doneBy: taskParseNullableString(json['done_by']),
      doneByName: taskParseString(json['done_by_name']),
      doneAt: taskParseDate(json['done_at']),
      late: taskParseBool(json['late']),
      canComplete: taskParseBool(json['can_complete']),
      canUndo: taskParseBool(json['can_undo']),
    );
  }

  static List<ChecklistItem> listFrom(dynamic value) => taskAsMapList(
    value,
  ).map(ChecklistItem.fromJson).where((i) => i.name.isNotEmpty).toList();
}

class ChecklistCounts {
  final int total;
  final int done;
  final int pending;
  final int overdue;

  const ChecklistCounts({
    this.total = 0,
    this.done = 0,
    this.pending = 0,
    this.overdue = 0,
  });

  /// What the list itself holds, when the server sent no counts.
  factory ChecklistCounts.of(Iterable<ChecklistItem> items) {
    var total = 0, done = 0, pending = 0, overdue = 0;
    for (final i in items) {
      total++;
      if (i.isDone) done++;
      if (i.isPending) pending++;
      if (i.isPending && i.overdue) overdue++;
    }
    return ChecklistCounts(
      total: total,
      done: done,
      pending: pending,
      overdue: overdue,
    );
  }

  factory ChecklistCounts.fromJson(
    Map<String, dynamic> json, {
    required ChecklistCounts fallback,
  }) {
    if (json.isEmpty) return fallback;
    return ChecklistCounts(
      total: taskParseInt(json['total'], fallback: fallback.total),
      done: taskParseInt(json['done'], fallback: fallback.done),
      pending: taskParseInt(json['pending'], fallback: fallback.pending),
      overdue: taskParseInt(json['overdue'], fallback: fallback.overdue),
    );
  }
}

/// `get_my_checklist`: today's checkpoints at one location, plus the ones
/// assigned to the caller personally.
class MyChecklist {
  final DateTime? businessDate;
  final List<ChecklistLocationRef> locations;
  final String? location;
  final List<ChecklistItem> items;
  final List<ChecklistItem> personItems;
  final ChecklistCounts counts;

  const MyChecklist({
    this.businessDate,
    this.locations = const [],
    this.location,
    this.items = const [],
    this.personItems = const [],
    this.counts = const ChecklistCounts(),
  });

  bool get isEmpty => items.isEmpty && personItems.isEmpty;

  String? get locationLabel {
    if (location == null) return null;
    for (final l in locations) {
      if (l.location == location) return l.display;
    }
    for (final i in items) {
      if (i.location == location && i.locationLabel.isNotEmpty) {
        return i.locationLabel;
      }
    }
    return location;
  }

  /// A copy with [item] swapped in wherever its name appears, and the counts
  /// recomputed when the server's were derived from the lists.
  MyChecklist replaceItem(ChecklistItem item) {
    List<ChecklistItem> swap(List<ChecklistItem> list) => [
      for (final i in list) i.name == item.name ? item : i,
    ];
    final nextItems = swap(items);
    final nextPerson = swap(personItems);
    return MyChecklist(
      businessDate: businessDate,
      locations: locations,
      location: location,
      items: nextItems,
      personItems: nextPerson,
      counts: ChecklistCounts.of([...nextItems, ...nextPerson]),
    );
  }

  factory MyChecklist.fromJson(Map<String, dynamic> json) {
    final items = ChecklistItem.listFrom(json['items']);
    final person = ChecklistItem.listFrom(json['person_items']);
    return MyChecklist(
      businessDate: taskParseDate(json['business_date']),
      locations: ChecklistLocationRef.listFrom(json['locations']),
      location: taskParseNullableString(json['location']),
      items: items,
      personItems: person,
      counts: ChecklistCounts.fromJson(
        taskAsMap(json['counts']),
        fallback: ChecklistCounts.of([...items, ...person]),
      ),
    );
  }
}

/// A recurring checkpoint definition (`Jarz Checklist Template`).
class ChecklistTemplate {
  final String? name;
  final String title;
  final String instructions;
  final String frequency;
  final List<String> weekdays;
  final String? weekday;
  final int? monthDay;
  final DateTime? onceDate;
  final ({int hour, int minute})? dueTime;
  final String targetType;
  final List<String> locations;
  final List<String> users;
  final String responseType;
  final String readingUnit;
  final double? readingMin;
  final double? readingMax;
  final bool photoRequired;
  final bool active;
  final String? createdByUser;
  final String scheduleLabel;

  const ChecklistTemplate({
    this.name,
    this.title = '',
    this.instructions = '',
    this.frequency = ChecklistFrequency.daily,
    this.weekdays = const [],
    this.weekday,
    this.monthDay,
    this.onceDate,
    this.dueTime,
    this.targetType = ChecklistTargetType.location,
    this.locations = const [],
    this.users = const [],
    this.responseType = ChecklistResponseType.check,
    this.readingUnit = '',
    this.readingMin,
    this.readingMax,
    this.photoRequired = false,
    this.active = true,
    this.createdByUser,
    this.scheduleLabel = '',
  });

  bool get isReading => responseType == ChecklistResponseType.reading;
  bool get targetsPeople => targetType == ChecklistTargetType.person;

  factory ChecklistTemplate.fromJson(Map<String, dynamic> json) {
    final targetType = taskParseString(
      json['target_type'],
      fallback: ChecklistTargetType.location,
    );
    final responseType = taskParseString(
      json['response_type'],
      fallback: ChecklistResponseType.check,
    );
    final monthDay = taskParseInt(json['month_day']);
    return ChecklistTemplate(
      name: taskParseNullableString(json['name']),
      title: taskParseString(json['title']),
      instructions: taskParseString(json['instructions']).trim(),
      frequency: taskParseString(
        json['frequency'],
        fallback: ChecklistFrequency.daily,
      ),
      weekdays: ChecklistWeekday.parseList(json['weekdays']),
      weekday: ChecklistWeekday.normalize(json['weekday']),
      monthDay: monthDay > 0 ? monthDay : null,
      onceDate: taskParseDate(json['once_date']),
      dueTime: checklistParseTime(json['due_time']),
      targetType: targetType.isEmpty ? ChecklistTargetType.location : targetType,
      locations: _stringOrFieldList(json['locations'], 'location'),
      users: _stringOrFieldList(json['users'], 'user'),
      responseType: responseType.isEmpty
          ? ChecklistResponseType.check
          : responseType,
      readingUnit: taskParseString(json['reading_unit']).trim(),
      readingMin: taskParseNullableDouble(json['reading_min']),
      readingMax: taskParseNullableDouble(json['reading_max']),
      photoRequired: taskParseBool(json['photo_required']),
      active: taskParseBool(json['active'], fallback: true),
      createdByUser: taskParseNullableString(json['created_by_user']),
      scheduleLabel: taskParseString(json['schedule_label']),
    );
  }

  /// The `save_template` payload. Only the fields the chosen frequency,
  /// target and response use are sent, so a stale weekday from an earlier
  /// choice never travels with a monthly checkpoint.
  Map<String, dynamic> toSaveJson() {
    final isReadingType = isReading;
    return {
      if (name != null) 'name': name,
      'title': title.trim(),
      'instructions': instructions.trim(),
      'frequency': frequency,
      'weekdays': frequency == ChecklistFrequency.daily
          ? weekdays.join(',')
          : '',
      'weekday': frequency == ChecklistFrequency.weekly ? weekday : null,
      'month_day': frequency == ChecklistFrequency.monthly ? monthDay : null,
      'once_date': frequency == ChecklistFrequency.once && onceDate != null
          ? taskFormatApiDate(onceDate!)
          : null,
      'due_time': dueTime == null
          ? null
          : checklistFormatApiTime(dueTime!.hour, dueTime!.minute),
      'target_type': targetType,
      'locations': targetsPeople ? const <String>[] : locations,
      'users': targetsPeople ? users : const <String>[],
      'response_type': responseType,
      'reading_unit': isReadingType ? readingUnit.trim() : '',
      'reading_min': isReadingType ? readingMin : null,
      'reading_max': isReadingType ? readingMax : null,
      'photo_required': photoRequired ? 1 : 0,
      'active': active ? 1 : 0,
    };
  }

  ChecklistTemplate copyWith({bool? active}) => ChecklistTemplate(
    name: name,
    title: title,
    instructions: instructions,
    frequency: frequency,
    weekdays: weekdays,
    weekday: weekday,
    monthDay: monthDay,
    onceDate: onceDate,
    dueTime: dueTime,
    targetType: targetType,
    locations: locations,
    users: users,
    responseType: responseType,
    readingUnit: readingUnit,
    readingMin: readingMin,
    readingMax: readingMax,
    photoRequired: photoRequired,
    active: active ?? this.active,
    createdByUser: createdByUser,
    scheduleLabel: scheduleLabel,
  );
}

class ComplianceLocation {
  final String location;
  final String label;
  final int total;
  final int done;
  final int late;
  final int missed;
  final int pending;
  final int outOfRange;

  /// 0.0 – 1.0, the server's own `rate` (done over the countable items).
  /// Null when nothing in the period could be counted yet, which is not the
  /// same as 0 %. A percent (> 1) from an older server is scaled down.
  final double? rate;

  const ComplianceLocation({
    required this.location,
    this.label = '',
    this.total = 0,
    this.done = 0,
    this.late = 0,
    this.missed = 0,
    this.pending = 0,
    this.outOfRange = 0,
    this.rate,
  });

  String get display => label.isNotEmpty ? label : location;

  factory ComplianceLocation.fromJson(Map<String, dynamic> json) {
    var rate = taskParseNullableDouble(json['rate']);
    if (rate != null && rate > 1) rate = rate / 100;
    return ComplianceLocation(
      location: taskParseString(json['location']),
      label: taskParseString(json['label']),
      total: taskParseInt(json['total']),
      done: taskParseInt(json['done']),
      late: taskParseInt(json['late']),
      missed: taskParseInt(json['missed']),
      pending: taskParseInt(json['pending']),
      outOfRange: taskParseInt(json['out_of_range']),
      rate: rate?.clamp(0.0, 1.0).toDouble(),
    );
  }
}

class ComplianceReport {
  final DateTime? fromDate;
  final DateTime? toDate;
  final List<ComplianceLocation> locations;
  final List<ChecklistItem> items;
  final List<ChecklistItem> problems;

  const ComplianceReport({
    this.fromDate,
    this.toDate,
    this.locations = const [],
    this.items = const [],
    this.problems = const [],
  });

  factory ComplianceReport.fromJson(Map<String, dynamic> json) =>
      ComplianceReport(
        fromDate: taskParseDate(json['from_date']),
        toDate: taskParseDate(json['to_date']),
        locations: taskAsMapList(json['locations'])
            .map(ComplianceLocation.fromJson)
            .toList(),
        items: ChecklistItem.listFrom(json['items']),
        problems: ChecklistItem.listFrom(json['problems']),
      );
}

/// The compliance screen's query. A value type, so it can key a provider.
class ComplianceQuery {
  final DateTime from;
  final DateTime to;
  final String? location;

  const ComplianceQuery({required this.from, required this.to, this.location});

  Map<String, dynamic> toParams() => {
    'from_date': taskFormatApiDate(from),
    'to_date': taskFormatApiDate(to),
    if (location != null && location!.isNotEmpty) 'location': location,
  };

  bool get isSingleDay =>
      from.year == to.year && from.month == to.month && from.day == to.day;

  @override
  bool operator ==(Object other) =>
      other is ComplianceQuery &&
      other.from == from &&
      other.to == to &&
      other.location == location;

  @override
  int get hashCode => Object.hash(from, to, location);
}
