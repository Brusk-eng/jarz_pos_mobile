import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations_en.dart';
import 'package:jarz_pos/src/features/replenishment/domain/carton_groups.dart';
import 'package:jarz_pos/src/features/replenishment/domain/carton_packing.dart';
import 'package:jarz_pos/src/features/replenishment/presentation/widgets/packing_guide_sheet.dart';

Carton _c(int n, CartonType t, Map<String, int> lines) {
  final c = Carton(number: n, type: t);
  lines.forEach((code, q) {
    c.lines.add(CartonLine(itemCode: code, name: code, size: 'medium', qty: q));
  });
  return c;
}

void main() {
  test('identical full cartons group, order of first appearance kept', () {
    final cartons = [
      _c(1, CartonType.large, {'BLUE': 20}),
      _c(2, CartonType.large, {'BLUE': 20}),
      _c(3, CartonType.large, {'LOTUS': 20}),
      _c(4, CartonType.large, {'BLUE': 20}),
    ];
    final groups = groupIdentical(cartons, cartonSignature);
    expect(groups.length, 2);
    expect(groups[0].map((c) => c.number), [1, 2, 4]);
    expect(groups[1].map((c) => c.number), [3]);
  });

  test('different contents or type never group', () {
    final groups = groupIdentical([
      _c(1, CartonType.large, {'A': 5, 'B': 3}),
      _c(2, CartonType.large, {'A': 5, 'B': 4}),
      _c(3, CartonType.b2b, {'A': 5, 'B': 3}),
    ], cartonSignature);
    expect(groups.length, 3);
  });

  test('numbers label', () {
    expect(cartonNumbersLabel([1, 2, 3, 4]), '1–4');
    expect(cartonNumbersLabel([1, 3, 5]), '1, 3, 5');
    expect(cartonNumbersLabel([7]), '7');
  });

  test('share text groups identical cartons, singles unchanged', () {
    final l10n = AppLocalizationsEn();
    final cartons = [
      for (var i = 1; i <= 4; i++) _c(i, CartonType.large, {'BLUE': 20}),
      _c(5, CartonType.b2b, {'LOTUS': 6}),
    ];
    final text = packingGuideText(
      l10n,
      'Dokki',
      PackingResult(cartons: cartons, unpacked: const [], totalJars: 86),
    );
    expect(text, contains('Cartons 1–4 (4 × Large carton, '));
    expect(text, contains('- BLUE × 20 each'));
    expect(text, contains('Carton 5'));
    expect(text, contains('- LOTUS × 6\n'.trimRight()));
    expect(text, isNot(contains('LOTUS × 6 each')));
  });
}
