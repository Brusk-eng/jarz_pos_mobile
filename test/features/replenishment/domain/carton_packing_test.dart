import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/replenishment/domain/carton_packing.dart';

PackLine _line(String name, String size, int qty) =>
    PackLine(itemCode: name, name: name, size: size, qty: qty);

void main() {
  group('packCartons', () {
    test('24 medium with no large cartons fills 2 B2B cartons', () {
      final r = packCartons([_line('Lotus', 'medium', 24)]);
      expect(r.cartons.length, 2);
      expect(r.b2bUsed, 2);
      expect(r.largeUsed, 0);
      expect(r.cartons.every((c) => c.type == CartonType.b2b), isTrue);
      expect(r.cartons.first.jars, 12);
      expect(r.cartons.first.fillPercent, 100);
      expect(r.totalJars, 24);
    });

    test('20 medium with 1 large carton in hand is one Large carton', () {
      final r = packCartons([_line('Lotus', 'medium', 20)], largeInHand: 1);
      expect(r.cartons.length, 1);
      expect(r.largeUsed, 1);
      expect(r.b2bUsed, 0);
      expect(r.cartons.single.fillPercent, 100);
    });

    test('4 large + 6 medium share exactly one B2B carton', () {
      final r = packCartons([
        _line('Mango', 'large', 4),
        _line('Lotus', 'medium', 6),
      ]);
      expect(r.cartons.length, 1);
      expect(r.cartons.single.type, CartonType.b2b);
      expect(r.cartons.single.usedUnits, 120);
    });

    test('8 large + 6 medium make 2 B2B cartons, the first is the 8 large', () {
      final r = packCartons([
        _line('Lotus', 'medium', 6),
        _line('Mango', 'large', 8),
      ]);
      expect(r.cartons.length, 2);
      expect(r.b2bUsed, 2);
      expect(r.cartons.first.lines.single.name, 'Mango');
      expect(r.cartons.first.lines.single.qty, 8);
      expect(r.cartons.last.lines.single.name, 'Lotus');
    });

    test('3 medium with 5 large cartons in hand drops to 1 B2B', () {
      final r = packCartons([_line('Lotus', 'medium', 3)], largeInHand: 5);
      expect(r.cartons.length, 1);
      expect(r.cartons.single.type, CartonType.b2b);
      expect(r.largeUsed, 0);
      expect(r.b2bUsed, 1);
    });

    test('unknown size is listed as unpacked, not packed', () {
      final r = packCartons([
        _line('Mystery', '', 5),
        _line('Lotus', 'medium', 2),
      ]);
      expect(r.unpacked.single.name, 'Mystery');
      expect(r.cartons.length, 1);
      expect(r.totalJars, 2);
    });

    test('empty input gives no cartons', () {
      final r = packCartons(const []);
      expect(r.cartons, isEmpty);
      expect(r.unpacked, isEmpty);
      expect(r.totalJars, 0);
      expect(r.isEmpty, isTrue);
    });

    test('zero quantities are ignored', () {
      final r = packCartons([_line('Lotus', 'medium', 0)]);
      expect(r.isEmpty, isTrue);
    });

    test('full single-flavour cartons come first, mixes at the end', () {
      final r = packCartons([
        _line('Lotus', 'medium', 30),
        _line('Molten', 'medium', 15),
        _line('Mango', 'medium', 5),
      ]);
      // Lotus 12+12, Molten 12 full; leftovers Lotus 6, Mango 5, Molten 3.
      expect(r.cartons.length, 5);
      final full = r.cartons.take(3).toList();
      expect(full.every((c) => c.lines.length == 1 && c.fillPercent == 100),
          isTrue);
      expect(full.map((c) => c.lines.single.name), ['Lotus', 'Lotus', 'Molten']);
      // Biggest leftovers first: Lotus 6 + Mango 5 share one, Molten 3 alone.
      expect(r.cartons[3].lines.map((l) => '${l.name}x${l.qty}'),
          ['Lotusx6', 'Mangox5']);
      expect(r.cartons[4].lines.single.name, 'Molten');
      expect(r.cartons[4].lines.single.qty, 3);
      expect(r.cartons.map((c) => c.number), [1, 2, 3, 4, 5]);
      expect(r.totalJars, 50);
    });

    test('an item never splits across two mixed cartons when it fits one', () {
      final r = packCartons([
        _line('A', 'medium', 7),
        _line('B', 'medium', 7),
        _line('C', 'medium', 5),
        _line('D', 'medium', 5),
      ]);
      // 7+5 and 7+5: two cartons, every leftover whole in one carton.
      expect(r.cartons.length, 2);
      for (final name in ['A', 'B', 'C', 'D']) {
        expect(
          r.cartons.where((c) => c.lines.any((l) => l.name == name)).length,
          1,
          reason: name,
        );
      }
    });

    test('a leftover bigger than a B2B carton spills once Large run out', () {
      // 1 Large in hand: Lotus 20 fills it; Molten 15 medium then goes to
      // B2B (12 a carton): one full B2B, the 3 left over alone at the end.
      final r = packCartons([
        _line('Lotus', 'medium', 20),
        _line('Molten', 'medium', 15),
      ], largeInHand: 1);
      expect(r.cartons.first.type, CartonType.large);
      expect(r.cartons.first.lines.single.qty, 20);
      expect(r.cartons[1].lines.single.qty, 12);
      expect(r.cartons.last.lines.single.qty, 3);
      expect(r.totalJars, 35);
    });
  });

  group('cartonPackKey', () {
    test('two identical full cartons get different keys', () {
      final r = packCartons([_line('Lotus', 'medium', 24)]);
      expect(
        cartonPackKey(r.cartons[0]),
        isNot(cartonPackKey(r.cartons[1])),
      );
    });

    test('the same plan gives the same keys, a changed qty does not', () {
      final a = packCartons([_line('Lotus', 'medium', 24)]);
      final b = packCartons([_line('Lotus', 'medium', 24)]);
      final c = packCartons([_line('Lotus', 'medium', 23)]);
      expect(cartonPackKey(a.cartons[0]), cartonPackKey(b.cartons[0]));
      expect(cartonPackKey(a.cartons[1]), isNot(cartonPackKey(c.cartons[1])));
    });
  });

  group('cartonPlanToJson', () {
    test('encodes totals, cartons and hand-packed lines', () {
      final r = packCartons([
        _line('Lotus Medium', 'medium', 30),
        _line('Mystery', '', 2),
      ], largeInHand: 1);
      final json = cartonPlanToJson(r);
      expect(json['version'], 1);
      expect(json['total_cartons'], r.cartons.length);
      expect(json['total_jars'], 30);
      expect(json['large'], 1);
      expect(json['b2b'], r.cartons.length - 1);
      final cartons = json['cartons'] as List;
      final first = cartons.first as Map;
      expect(first['number'], 1);
      expect(first['type'], 'large');
      expect(first['jars'], 20);
      expect(first['lines'], [
        {'item_code': 'Lotus Medium', 'item_name': 'Lotus Medium', 'qty': 20},
      ]);
      expect((cartons.last as Map)['type'], 'b2b');
      expect(json['unpacked'], [
        {'item_code': 'Mystery', 'item_name': 'Mystery', 'qty': 2},
      ]);
    });
  });
}
