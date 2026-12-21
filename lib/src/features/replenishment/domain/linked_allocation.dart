/// One branch's stake in a single item, as the linked allocation sees it.
class LinkedBranchQty {
  const LinkedBranchQty({
    required this.warehouse,
    required this.qty,
    this.onHand = 0,
    this.sellsPerDay = 0,
  });

  final String warehouse;

  /// What is currently assigned to this branch (typed or recommended).
  final double qty;

  /// The branch's own stock of the item, for days-of-cover-after-send.
  final double onHand;
  final double sellsPerDay;

  /// Days the branch would last if [sent] jars arrived. A branch that never
  /// sells the item lasts forever, so it is the first to give a jar up.
  double coverAfter(double sent) =>
      sellsPerDay > 0 ? (onHand + sent) / sellsPerDay : double.infinity;
}

/// Free stock left at the factory for one item: the pool minus everything
/// assigned to branches. Negative means over-assigned.
double factoryLeft(double pool, Iterable<LinkedBranchQty> branches) =>
    pool - branches.fold<double>(0, (sum, b) => sum + b.qty);

/// Applies "set [target] to [desired]" on one item while keeping the column
/// total within [pool] (the factory's free stock of that item).
///
/// - Lowering returns the jars to the factory; nobody else gains them.
/// - Raising takes first from the factory's remainder, then from the other
///   branch with qty > 0 and the highest cover AFTER its send (ties: the
///   larger qty, then warehouse name so the answer never shuffles), one jar at
///   a time so the choice follows the cover as it drops.
/// - A raise is capped at what can be taken; it never over-draws the pool.
///
/// Returns the new quantity per warehouse for EVERY branch passed in.
Map<String, double> applyLinkedQty({
  required double pool,
  required List<LinkedBranchQty> branches,
  required String target,
  required double desired,
}) {
  final qty = {for (final b in branches) b.warehouse: b.qty};
  final byWarehouse = {for (final b in branches) b.warehouse: b};
  final current = qty[target];
  if (current == null) return qty;
  final wanted = desired < 0 ? 0.0 : desired;

  if (wanted <= current) {
    qty[target] = wanted;
    return qty;
  }

  var need = wanted - current;
  var left = factoryLeft(pool, branches);
  if (left < 0) left = 0;

  var taken = 0.0;
  final fromFactory = need < left ? need : left;
  taken += fromFactory;
  need -= fromFactory;

  while (need > 1e-9) {
    String? donor;
    var donorCover = 0.0;
    var donorQty = 0.0;
    for (final entry in qty.entries) {
      if (entry.key == target || entry.value <= 1e-9) continue;
      final cover = byWarehouse[entry.key]!.coverAfter(entry.value);
      final better =
          donor == null ||
          cover > donorCover ||
          (cover == donorCover &&
              (entry.value > donorQty ||
                  (entry.value == donorQty && entry.key.compareTo(donor) < 0)));
      if (better) {
        donor = entry.key;
        donorCover = cover;
        donorQty = entry.value;
      }
    }
    if (donor == null) break;
    final step = [1.0, need, qty[donor]!].reduce((a, b) => a < b ? a : b);
    qty[donor] = qty[donor]! - step;
    taken += step;
    need -= step;
  }

  qty[target] = current + taken;
  return qty;
}
