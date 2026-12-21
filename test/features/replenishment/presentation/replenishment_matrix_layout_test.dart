import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'replenishment_matrix_fixture.dart';

void expectNoHorizontalScroll(WidgetTester tester) {
  final horizontal = tester
      .widgetList<Scrollable>(find.byType(Scrollable))
      .where(
        (s) =>
            s.axisDirection == AxisDirection.left ||
            s.axisDirection == AxisDirection.right,
      );
  expect(horizontal, isEmpty);
}

void main() {
  const three = ['Nasr city', 'Dokki', '6th of October'];
  const five = ['Nasr city', 'Dokki', '6th of October', 'Maadi', 'Zayed'];

  Future<void> check(
    WidgetTester tester,
    Size size,
    List<String> names, {
    Locale locale = const Locale('en'),
  }) async {
    await pumpMatrix(
      tester,
      size: size,
      branchNames: names,
      locale: locale,
    );
    expect(tester.takeException(), isNull);
    expectNoHorizontalScroll(tester);
    // Every branch header and the first item's steppers are on screen.
    expect(find.byIcon(Icons.add_circle_outline), findsWidgets);
    final width = size.width;
    for (final e in find.byType(Checkbox).evaluate()) {
      final box = e.renderObject! as RenderBox;
      final right = box.localToGlobal(Offset(box.size.width, 0)).dx;
      expect(right <= width + 0.5, isTrue);
    }
  }

  testWidgets('360x800 with 3 branches: no overflow, no horizontal scroll', (
    tester,
  ) => check(tester, const Size(360, 800), three));

  testWidgets('360x800 with 5 branches: no overflow, no horizontal scroll', (
    tester,
  ) => check(tester, const Size(360, 800), five));

  testWidgets('360x800 Arabic RTL: no overflow, no horizontal scroll', (
    tester,
  ) => check(tester, const Size(360, 800), three, locale: const Locale('ar')));

  testWidgets('1024x768: no overflow, no horizontal scroll', (tester) async {
    await check(tester, const Size(1024, 768), three);
    // The item names sit in a column of at most ~28% of the width.
    final name = find.text('Lotus Large').first;
    final box = tester.renderObject<RenderBox>(name);
    expect(box.size.width <= 1024 * 0.28 + 1, isTrue);
  });
}
