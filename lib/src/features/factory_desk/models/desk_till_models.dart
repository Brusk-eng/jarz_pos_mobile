/// The Factory Desk till (topic factory-desk): courier cash for desk orders
/// lands here, held by the factory manager. There is no shift on the desk; a
/// weekly count replaces it.
///
/// Plain classes with defensive `fromJson`, like the other cash screens: a
/// missing or oddly typed key reads as empty rather than throwing.
library;

double _toDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString().trim() ?? '') ?? 0.0;
}

int? _toIntOrNull(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString().trim());
}

bool _toBool(dynamic value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final text = value?.toString().trim().toLowerCase() ?? '';
  return text == 'true' || text == '1';
}

String? _nullIfBlank(dynamic value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

/// Which way a count came out. The difference is counted minus expected, so a
/// positive one is cash over and a negative one cash short.
enum TillDifferenceKind { over, short, exact }

TillDifferenceKind tillDifferenceKind(double difference) {
  // Half a piastre either way is a match: a float artefact, not money.
  if (difference > 0.005) return TillDifferenceKind.over;
  if (difference < -0.005) return TillDifferenceKind.short;
  return TillDifferenceKind.exact;
}

/// Counted minus expected, rounded to the piastre.
double tillDifference({required double expected, required double counted}) =>
    ((counted - expected) * 100).roundToDouble() / 100;

/// The last count, as `get_desk_till_status` summarises it.
class DeskTillLastCount {
  const DeskTillLastCount({
    this.date,
    this.counted = 0,
    this.difference = 0,
    this.by,
  });

  final String? date;
  final double counted;
  final double difference;
  final String? by;

  factory DeskTillLastCount.fromJson(Map<String, dynamic> json) =>
      DeskTillLastCount(
        date: _nullIfBlank(json['date'] ?? json['posting_date']),
        counted: _toDouble(json['counted'] ?? json['counted_amount']),
        difference: _toDouble(json['difference']),
        by: _nullIfBlank(
          json['by'] ?? json['counted_by_name'] ?? json['counted_by'],
        ),
      );
}

/// `get_desk_till_status()`.
class DeskTillStatus {
  const DeskTillStatus({
    this.tillAccount,
    this.balance = 0,
    this.lastCount,
    this.daysSinceCount,
    this.canCount = false,
  });

  final String? tillAccount;

  /// What the books say the till holds: the expected amount of a count.
  final double balance;
  final DeskTillLastCount? lastCount;

  /// Null when the till was never counted.
  final int? daysSinceCount;
  final bool canCount;

  factory DeskTillStatus.fromJson(Map<String, dynamic> json) {
    final last = json['last_count'];
    return DeskTillStatus(
      tillAccount: _nullIfBlank(json['till_account']),
      balance: _toDouble(json['balance']),
      lastCount: last is Map
          ? DeskTillLastCount.fromJson(Map<String, dynamic>.from(last))
          : null,
      daysSinceCount: _toIntOrNull(json['days_since_count']),
      canCount: _toBool(json['can_count']),
    );
  }
}

/// One `Jarz Till Count` row, from `get_desk_till_counts`.
class DeskTillCount {
  const DeskTillCount({
    this.name = '',
    this.postingDate,
    this.expected = 0,
    this.counted = 0,
    this.difference = 0,
    this.journalEntry,
    this.remarks,
    this.countedBy,
  });

  final String name;
  final String? postingDate;
  final double expected;
  final double counted;
  final double difference;
  final String? journalEntry;
  final String? remarks;
  final String? countedBy;

  factory DeskTillCount.fromJson(Map<String, dynamic> json) => DeskTillCount(
    name: json['name']?.toString() ?? '',
    postingDate: _nullIfBlank(json['posting_date'] ?? json['date']),
    expected: _toDouble(json['expected_amount'] ?? json['expected']),
    counted: _toDouble(json['counted_amount'] ?? json['counted']),
    difference: _toDouble(json['difference']),
    journalEntry: _nullIfBlank(json['journal_entry']),
    remarks: _nullIfBlank(json['remarks']),
    countedBy: _nullIfBlank(
      json['counted_by_name'] ?? json['counted_by'] ?? json['by'],
    ),
  );

  /// Reads the counts list whether the server returns it bare or wrapped
  /// (`{counts: [...]}` / `{rows: [...]}`).
  static List<DeskTillCount> listFrom(dynamic message) {
    final raw = message is List
        ? message
        : message is Map
        ? (message['counts'] ?? message['rows'] ?? message['data'])
        : null;
    if (raw is! List) return const [];
    return [
      for (final row in raw.whereType<Map>())
        DeskTillCount.fromJson(Map<String, dynamic>.from(row)),
    ];
  }
}
