import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/replenishment/domain/linked_allocation.dart';

LinkedBranchQty _b(
  String w,
  double qty, {
  double onHand = 0,
  double perDay = 1,
}) => LinkedBranchQty(
  warehouse: w,
  qty: qty,
  onHand: onHand,
  sellsPerDay: perDay,
);

void main() {
  test('plus from an empty factory takes from the richest-cover branch', () {
    // Cover after send: A (0+10)/1 = 10, C (0+4)/1 = 4.
    final r = applyLinkedQty(
      pool: 14,
      branches: [_b('A', 10), _b('B', 0), _b('C', 4)],
      target: 'B',
      desired: 1,
    );
    expect(r, {'A': 9.0, 'B': 1.0, 'C': 4.0});
  });

  test('plus with factory stock leaves the other branches alone', () {
    final r = applyLinkedQty(
      pool: 20,
      branches: [_b('A', 10), _b('B', 0)],
      target: 'B',
      desired: 1,
    );
    expect(r, {'A': 10.0, 'B': 1.0});
    expect(factoryLeft(20, [_b('A', 10), _b('B', 1)]), 9);
  });

  test('minus returns the jar to the factory, nobody else gets it', () {
    final r = applyLinkedQty(
      pool: 14,
      branches: [_b('A', 10), _b('B', 4)],
      target: 'B',
      desired: 3,
    );
    expect(r, {'A': 10.0, 'B': 3.0});
    expect(factoryLeft(14, [_b('A', 10), _b('B', 3)]), 1);
  });

  test('minus never goes below zero', () {
    final r = applyLinkedQty(
      pool: 5,
      branches: [_b('A', 2)],
      target: 'A',
      desired: -4,
    );
    expect(r['A'], 0);
  });

  test('typed increase takes factory first then the donor, capped', () {
    // pool 10, A 6, B 2 -> left 2. B asks for 20: +2 factory, +6 from A max.
    final r = applyLinkedQty(
      pool: 10,
      branches: [_b('A', 6), _b('B', 2)],
      target: 'B',
      desired: 20,
    );
    expect(r, {'A': 0.0, 'B': 10.0});
  });

  test('typed increase split across factory and donor', () {
    final r = applyLinkedQty(
      pool: 10,
      branches: [_b('A', 6), _b('B', 2)],
      target: 'B',
      desired: 5, // +3: 2 from factory, 1 from A
    );
    expect(r, {'A': 5.0, 'B': 5.0});
  });

  test('the total never exceeds the pool', () {
    final r = applyLinkedQty(
      pool: 9,
      branches: [_b('A', 3), _b('B', 3), _b('C', 3)],
      target: 'C',
      desired: 100,
    );
    expect(r.values.fold<double>(0, (s, v) => s + v), 9);
    expect(r['C'], 9);
  });

  test('donor choice follows cover after send, re-evaluated per jar', () {
    // Jars 1-2 from A (cover 11, 10 vs C 9); jar 3 ties at 9 -> larger qty
    // (C 9 vs A 6) gives; jar 4 A (9) beats C (8).
    final r = applyLinkedQty(
      pool: 17,
      branches: [
        _b('A', 8, onHand: 3),
        _b('B', 0),
        _b('C', 9),
      ],
      target: 'B',
      desired: 4,
    );
    expect(r['A'], 5); // gave 3
    expect(r['C'], 8); // gave 1
    expect(r['B'], 4);
  });

  test('a branch that never sells gives first', () {
    final r = applyLinkedQty(
      pool: 8,
      branches: [
        _b('A', 4, perDay: 0),
        _b('B', 0),
        _b('C', 4, perDay: 1),
      ],
      target: 'B',
      desired: 2,
    );
    expect(r, {'A': 2.0, 'B': 2.0, 'C': 4.0});
  });

  test('exact tie goes to the larger qty, then the warehouse name', () {
    // Both cover 5 after send; B holds more (qty 5, onHand 0) vs A (qty 3,
    // onHand 2): same cover (5), larger qty wins.
    var r = applyLinkedQty(
      pool: 8,
      branches: [
        _b('A', 3, onHand: 2),
        _b('B', 5),
        _b('T', 0),
      ],
      target: 'T',
      desired: 1,
    );
    expect(r['B'], 4);
    expect(r['A'], 3);
    // Full tie: alphabetical.
    r = applyLinkedQty(
      pool: 8,
      branches: [_b('Z', 4), _b('A', 4), _b('T', 0)],
      target: 'T',
      desired: 1,
    );
    expect(r['A'], 3);
    expect(r['Z'], 4);
  });

  test('an unknown target changes nothing', () {
    final r = applyLinkedQty(
      pool: 4,
      branches: [_b('A', 4)],
      target: 'X',
      desired: 2,
    );
    expect(r, {'A': 4.0});
  });
}
