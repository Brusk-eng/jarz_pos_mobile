// Groups identical cartons so "4 × full Blueberry Medium" reads as one line.
//
// Pure Dart on purpose. Grouping is display only: carton numbers, tick keys
// and the packing itself stay per carton.

import 'carton_packing.dart';

/// Groups [items] that share a [signature], keeping the order of first
/// appearance (a later identical item joins the group of its first twin).
List<List<T>> groupIdentical<T>(
  List<T> items,
  String Function(T item) signature,
) {
  final groups = <String, List<T>>{};
  for (final item in items) {
    groups.putIfAbsent(signature(item), () => <T>[]).add(item);
  }
  return groups.values.toList();
}

/// Same type and the same lines (item code and qty, in order).
String cartonSignature(Carton carton) {
  final lines = carton.lines.map((l) => '${l.itemCode}x${l.qty}').join(',');
  return '${carton.type.name}|$lines';
}

/// "1–4" for consecutive numbers, else "1, 3, 5". One number stays "3".
String cartonNumbersLabel(List<int> numbers) {
  if (numbers.isEmpty) return '';
  final sorted = [...numbers]..sort();
  if (sorted.length == 1) return '${sorted.first}';
  var consecutive = true;
  for (var i = 1; i < sorted.length; i++) {
    if (sorted[i] != sorted[i - 1] + 1) {
      consecutive = false;
      break;
    }
  }
  return consecutive ? '${sorted.first}–${sorted.last}' : sorted.join(', ');
}
