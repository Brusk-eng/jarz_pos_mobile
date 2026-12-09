import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/features/assets/state/library_state.dart';

import 'assets_test_utils.dart';

Finder key(String k) => find.byKey(ValueKey(k));

void main() {
  group('Library filters: what the server is asked to leave out', () {
    test('by default Old creative, Retired and Skipped are left out', () {
      const f = AssetFilters();
      expect(f.excludeKind, 'Old creative');
      expect(f.excludeStatus, 'Retired,Skipped');
      expect(f.any, isFalse);
    });

    test('Show brings everything back', () {
      final f = const AssetFilters().copyWith(showOld: true);
      expect(f.excludeKind, isNull);
      expect(f.excludeStatus, isNull);
    });

    test('a kind or status the person picks wins', () {
      final kind = const AssetFilters().copyWith(kind: 'Clip');
      expect(kind.excludeKind, isNull);
      expect(kind.excludeStatus, 'Retired,Skipped');
      final old = const AssetFilters().copyWith(kind: 'Old creative');
      expect(old.excludeKind, isNull);
      expect(old.excludeStatus, isNull);
      final status = const AssetFilters().copyWith(status: 'Retired');
      expect(status.excludeStatus, isNull);
      expect(status.excludeKind, 'Old creative');
    });

    test('Used / Not used counts as a filter', () {
      expect(const AssetFilters().copyWith(used: true).any, isTrue);
      expect(const AssetFilters().copyWith(used: false).used, isFalse);
      final cleared = const AssetFilters()
          .copyWith(used: true)
          .copyWith(used: null);
      expect(cleared.used, isNull);
    });
  });

  group('Library screen', () {
    late AssetsHarness h;
    setUp(() => h = AssetsHarness());

    testWidgets('opens on useful files, with the two chips', (tester) async {
      await pumpAssets(tester, h);
      final first = h.api.listCalls.first;
      expect(first['exclude_kind'], 'Old creative');
      expect(first['exclude_status'], 'Retired,Skipped');
      expect(first['exclude_format'], 'story'); // the founder starts with it on
      expect(find.text('Old creatives hidden · Show'), findsOneWidget);
      expect(find.text('Stories hidden · Show'), findsOneWidget);
    });

    testWidgets('Show old creatives reads the Library again without them', (
      tester,
    ) async {
      await pumpAssets(tester, h);
      await tester.tap(key('old-creatives-chip'));
      await tester.pumpAndSettle();
      final last = h.api.listCalls.last;
      expect(last['exclude_kind'], isNull);
      expect(last['exclude_status'], isNull);
      expect(find.text('Hide old creatives'), findsOneWidget);
    });

    testWidgets('Show stories drops the story filter', (tester) async {
      await pumpAssets(tester, h);
      await tester.tap(key('hide-stories-chip'));
      await tester.pumpAndSettle();
      expect(h.api.listCalls.last['exclude_format'], isNull);
      expect(find.text('Hide stories'), findsOneWidget);
    });

    testWidgets('the Used filter asks for used and not used files', (
      tester,
    ) async {
      await pumpAssets(tester, h);
      await tester.ensureVisible(key('filter-used'));
      await tester.tap(key('filter-used'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not used').last);
      await tester.pumpAndSettle();
      expect(h.api.listCalls.last['used'], 'false');
      await tester.ensureVisible(key('filter-used'));
      await tester.tap(key('filter-used'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Used').last);
      await tester.pumpAndSettle();
      expect(h.api.listCalls.last['used'], 'true');
    });
  });
}
