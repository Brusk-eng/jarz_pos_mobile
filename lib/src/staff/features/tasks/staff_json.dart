/// Tolerant JSON helpers shared by the staff feature screens.
library;

Map<String, dynamic> asMap(Object? v) {
  if (v is Map<String, dynamic>) return v;
  if (v is Map) return v.map((k, val) => MapEntry(k.toString(), val));
  return <String, dynamic>{};
}

List<Map<String, dynamic>> asMapList(Object? v) {
  if (v is List) {
    return v.whereType<Map>().map(asMap).toList();
  }
  return <Map<String, dynamic>>[];
}

String str(Object? v, [String fallback = '']) {
  if (v == null) return fallback;
  final s = v.toString();
  return s == 'null' ? fallback : s;
}

num? numOf(Object? v) {
  if (v is num) return v;
  if (v is String) return num.tryParse(v);
  return null;
}

bool boolOf(Object? v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) return v == '1' || v.toLowerCase() == 'true';
  return false;
}

/// First non-empty value among [keys].
String pick(Map<String, dynamic> m, List<String> keys, [String fallback = '']) {
  for (final k in keys) {
    final s = str(m[k]);
    if (s.isNotEmpty) return s;
  }
  return fallback;
}

/// "2026-12-05 14:30:00" -> "2026-12-05" ; keeps short dates untouched.
String dateOnly(String s) => s.length >= 10 ? s.substring(0, 10) : s;

String fmtAmount(num? n) {
  if (n == null) return '';
  return n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(2);
}
