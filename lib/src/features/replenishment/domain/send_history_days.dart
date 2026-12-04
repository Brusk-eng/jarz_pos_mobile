// Day grouping for the send history. Pure Dart so it is unit-tested without a
// widget tree.

import '../data/models/send_history.dart';

class SendDay {
  const SendDay({required this.day, required this.sends});

  /// Midnight of the day, or null for sends with no timestamp.
  final DateTime? day;
  final List<SendRecord> sends;

  /// Jars that really left that day (cancelled and rejected sends excluded).
  double get jars =>
      sends.where((s) => s.counts).fold(0.0, (sum, s) => sum + s.totalSent);
}

/// Newest day first, newest send first inside a day.
List<SendDay> groupSendsByDay(List<SendRecord> sends) {
  final sorted = [...sends]
    ..sort((a, b) {
      final x = a.sentAt, y = b.sentAt;
      if (x == null && y == null) return 0;
      if (x == null) return 1;
      if (y == null) return -1;
      return y.compareTo(x);
    });
  final byDay = <DateTime?, List<SendRecord>>{};
  for (final s in sorted) {
    final t = s.sentAt;
    final key = t == null ? null : DateTime(t.year, t.month, t.day);
    byDay.putIfAbsent(key, () => []).add(s);
  }
  return [for (final e in byDay.entries) SendDay(day: e.key, sends: e.value)];
}

/// Distinct branch names present, sorted.
List<String> branchesIn(List<SendRecord> sends) =>
    {for (final s in sends) s.branch}.where((b) => b.isNotEmpty).toList()
      ..sort();

/// Whole numbers without ".0"; otherwise up to two decimals.
String formatQty(double v) {
  if (v == v.roundToDouble()) return v.round().toString();
  var s = v.toStringAsFixed(2);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return s;
}

/// 0 for today, 1 for yesterday, else null.
int? daysAgo(DateTime day, DateTime today) {
  final a = DateTime.utc(day.year, day.month, day.day);
  final b = DateTime.utc(today.year, today.month, today.day);
  final d = b.difference(a).inDays;
  return (d == 0 || d == 1) ? d : null;
}
