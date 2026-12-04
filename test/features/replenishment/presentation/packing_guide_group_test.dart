import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/replenishment/data/models/branch_replenishment.dart';
import 'package:jarz_pos/src/features/replenishment/presentation/widgets/packing_guide_sheet.dart';

/// 48 medium Lotus = four identical full B2B cartons.
ReplenishmentBranch _branch() => ReplenishmentBranch.fromJson({
  'warehouse': 'Dokki - J',
  'branch': 'Dokki',
  'items': [
    {
      'item_code': 'LOTUS-M',
      'item_name': 'Lotus Medium',
      'stock_uom': 'Nos',
      'on_hand': 0,
      'reserved_qty': 0,
      'sells_per_day': 2.0,
      'target_days': 21,
      'suggested_qty': 48,
      'available_at_source': 100,
      'send_now': 48,
      'short_by': 0,
      'item_group': 'Medium',
      'jar_size': 'medium',
    },
  ],
});

void main() {
  testWidgets('identical cartons show as one tristate group card', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: PackingGuideSheet(branch: _branch())),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('0 of 4 cartons packed'), findsOneWidget);
    expect(find.textContaining('4 × B2B carton'), findsOneWidget);
    expect(find.text('Cartons 1–4'), findsOneWidget);
    expect(find.text('Lotus Medium × 12 each'), findsOneWidget);
    expect(find.byType(Checkbox), findsOneWidget);

    // Expand: one row per carton; tick one -> partial.
    await tester.tap(find.textContaining('4 × B2B carton'));
    await tester.pumpAndSettle();
    expect(find.byType(Checkbox), findsNWidgets(5));
    await tester.tap(find.text('Carton 2'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 4 cartons packed'), findsOneWidget);
    expect(find.text('1 of 4 packed'), findsOneWidget);
    expect(find.textContaining('Done ('), findsNothing);

    // Group tick ticks the rest, then the group moves to Done.
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('All cartons packed'), findsOneWidget);
    expect(find.text('Done (1)'), findsOneWidget);

    // Unticking all from Done.
    await tester.tap(find.text('Done (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('0 of 4 cartons packed'), findsOneWidget);
  });
}
