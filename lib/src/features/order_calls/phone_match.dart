/// Phone-number matching between the Android call log and Kanban customers.
///
/// Egyptian numbers show up as `01012345678`, `+201012345678`,
/// `00201012345678` or `201012345678`; all four reduce to the same key, the
/// 10 digits after the trunk/country prefix (`1012345678`). Anything else is
/// compared as bare digits (last 10 when longer).
library;

/// Reduces [raw] to its comparison key. Empty when there are no digits.
String phoneKey(String? raw) {
  if (raw == null) return '';
  var d = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.isEmpty) return '';
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('20') && d.length >= 12) {
    d = d.substring(2);
  } else if (d.startsWith('0')) {
    d = d.substring(1);
  }
  if (d.length > 10) d = d.substring(d.length - 10);
  return d;
}

/// True when both numbers name the same line. Too-short keys never match, so a
/// stray service code cannot be mistaken for a customer.
bool phonesMatch(String? a, String? b) {
  final ka = phoneKey(a);
  final kb = phoneKey(b);
  if (ka.length < 7 || kb.length < 7) return false;
  return ka == kb;
}
