import 'delivery_slot.dart';

/// When a Factory Desk order is delivered: a date, plus an optional time
/// window. The desk has no slot grid.
///
/// It travels as an ordinary selected [DeliverySlot], so checkout sends the
/// very fields a branch order sends - `required_delivery_datetime`, and
/// `delivery_end_datetime` only when a window is set - and nothing else in the
/// cart has to know the difference. A date with no window is the date at
/// 00:00 with no end, which the server stores as "date only".
class DeskDelivery {
  /// The delivery day; only its date part counts.
  final DateTime date;

  /// Window start and end, minutes after midnight. Both or neither.
  final int? fromMinutes;
  final int? toMinutes;

  DeskDelivery({required DateTime date, this.fromMinutes, this.toMinutes})
    : date = DateTime(date.year, date.month, date.day),
      assert(
        (fromMinutes == null) == (toMinutes == null),
        'a window needs both ends',
      );

  bool get hasWindow => fromMinutes != null && toMinutes != null;

  /// A window is usable when its end is after its start, on the same day.
  static bool isValidWindow(int from, int to) =>
      from >= 0 && to <= 24 * 60 && to > from;

  DeskDelivery withoutWindow() => DeskDelivery(date: date);

  DeskDelivery withWindow(int from, int to) =>
      DeskDelivery(date: date, fromMinutes: from, toMinutes: to);

  DeskDelivery withDate(DateTime value) =>
      DeskDelivery(date: value, fromMinutes: fromMinutes, toMinutes: toMinutes);

  static String _two(int value) => value.toString().padLeft(2, '0');

  /// `2026-12-14`
  String get dateText =>
      '${date.year.toString().padLeft(4, '0')}-${_two(date.month)}-${_two(date.day)}';

  /// `HH:MM` for minutes after midnight.
  static String clock(int minutes) =>
      '${_two(minutes ~/ 60)}:${_two(minutes % 60)}';

  /// The slot checkout sends. Marked as the operator's own choice (it is), so
  /// the server never treats it as an aged app default.
  DeliverySlot toSlot() {
    final startTime = hasWindow ? '${clock(fromMinutes!)}:00' : '00:00:00';
    final window = hasWindow
        ? '${clock(fromMinutes!)} - ${clock(toMinutes!)}'
        : '';
    return DeliverySlot(
      date: dateText,
      time: startTime,
      datetime: '$dateText $startTime',
      endDatetime: hasWindow ? '$dateText ${clock(toMinutes!)}:00' : '',
      label: window.isEmpty ? dateText : '$dateText $window',
      dayLabel: dateText,
      timeLabel: window,
      isDefault: false,
    );
  }

  /// Reads back a slot this class built. Null for anything it cannot parse.
  static DeskDelivery? fromSlot(DeliverySlot? slot) {
    if (slot == null) return null;
    final start = DateTime.tryParse(slot.datetime);
    if (start == null) return null;
    final end = slot.endDatetime.trim().isEmpty
        ? null
        : DateTime.tryParse(slot.endDatetime);
    if (end == null) return DeskDelivery(date: start);
    final from = start.hour * 60 + start.minute;
    final to = end.hour * 60 + end.minute;
    if (!isValidWindow(from, to)) return DeskDelivery(date: start);
    return DeskDelivery(date: start, fromMinutes: from, toMinutes: to);
  }
}
