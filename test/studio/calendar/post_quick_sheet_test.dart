import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../pieces/harness.dart';

/// A poster shares or marks a post straight from the calendar: one tap on the
/// card's share icon, no piece or version page in between.
void main() {
  testWidgets('the card share icon opens the quick sheet', (tester) async {
    await pumpFeature(tester, location: '/calendar', height: 3000);
    final quick = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey &&
          (w.key! as ValueKey).value.toString().startsWith('post-quick-SP'),
    );
    expect(quick, findsWidgets);
    await tester.ensureVisible(quick.first);
    await tester.tap(quick.first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('post-quick-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('post-quick-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick-open-post')), findsOneWidget);
  });

  testWidgets('a long press on the card opens the same sheet', (tester) async {
    await pumpFeature(tester, location: '/calendar', height: 3000);
    final tile = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey &&
          (w.key! as ValueKey).value.toString().startsWith('post-tile-'),
    );
    await tester.ensureVisible(tile.first);
    await tester.longPress(tile.first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('post-quick-sheet')), findsOneWidget);
  });
}
