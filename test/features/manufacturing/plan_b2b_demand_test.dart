// Factory Desk demand on the production plan (topic factory-desk): jars booked
// by undispatched desk and factory-shipped orders arrive as
// `b2b_committed_qty` and show on the Plan row as "B2B orders". An older
// server sends nothing, and the row is unchanged.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/manufacturing/data/models/batch_line.dart';
import 'package:jarz_pos/src/features/manufacturing/data/models/daily_plan.dart';
import 'package:jarz_pos/src/features/manufacturing/data/models/production_suggestion.dart';
import 'package:jarz_pos/src/features/manufacturing/data/repositories/production_basket_repository.dart';
import 'package:jarz_pos/src/features/manufacturing/presentation/widgets/plan_jar_row.dart';
import 'package:jarz_pos/src/features/manufacturing/state/daily_plan_providers.dart';
import 'package:jarz_pos/src/features/manufacturing/state/plan_board_providers.dart';
import 'package:jarz_pos/src/features/manufacturing/state/production_providers.dart';

class _FakeBasketRepository implements ProductionBasketRepository {
  ProductionBasket? saved;

  @override
  Future<ProductionBasket?> load() async => saved;
  @override
  Future<void> save(ProductionBasket basket) async => saved = basket;
  @override
  Future<void> clear() async => saved = null;
}

class _StubSuggestions extends ProductionSuggestionsNotifier {
  _StubSuggestions(this._page);
  final ProductionSuggestionsPage _page;
  @override
  Future<ProductionSuggestionsPage> build() async => _page;
}

Future<PlanBoard> _board({
  required List<ProductionSuggestion> suggestions,
  required List<DailyPlanItem> items,
}) async {
  final container = ProviderContainer(
    overrides: [
      productionBasketRepositoryProvider.overrideWithValue(
        _FakeBasketRepository(),
      ),
      productionSuggestionsProvider.overrideWith(
        () => _StubSuggestions(ProductionSuggestionsPage(items: suggestions)),
      ),
      dailyPlanTemplateProvider.overrideWith(
        (ref) async => DailyPlanTemplate(items: items),
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(productionSuggestionsProvider.future);
  await container.read(dailyPlanTemplateProvider.future);
  return container.read(planBoardProvider);
}

Widget _row(PlanRow row) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: PlanJarRow(
      row: row,
      quantity: 0,
      onQuantityChanged: (_) {},
      onUseSuggestion: () {},
    ),
  ),
);

void main() {
  group('parsing', () {
    test('both responses read b2b_committed_qty, defaulting to 0', () {
      expect(
        ProductionSuggestion.fromJson({
          'item_code': 'TIR-L',
          'b2b_committed_qty': 24,
        }).b2bCommittedQty,
        24,
      );
      expect(
        ProductionSuggestion.fromJson({'item_code': 'TIR-L'}).b2bCommittedQty,
        0,
      );
      expect(
        DailyPlanItem.fromJson({
          'item_code': 'TIR-L',
          'b2b_committed_qty': 12.0,
        }).b2bCommittedQty,
        12,
      );
      expect(DailyPlanItem.fromJson({'item_code': 'X'}).b2bCommittedQty, 0);
    });
  });

  group('plan board', () {
    test('a row carries the B2B demand from either endpoint', () async {
      final board = await _board(
        suggestions: const [
          ProductionSuggestion(itemCode: 'A', b2bCommittedQty: 24),
          ProductionSuggestion(itemCode: 'B'),
        ],
        items: const [
          DailyPlanItem(itemCode: 'A', itemGroup: 'Jars'),
          DailyPlanItem(itemCode: 'B', itemGroup: 'Jars', b2bCommittedQty: 6),
          DailyPlanItem(itemCode: 'C', itemGroup: 'Jars'),
        ],
      );
      final byCode = {for (final r in board.rows) r.itemCode: r};
      expect(byCode['A']!.b2bCommittedJars, 24);
      expect(byCode['B']!.b2bCommittedJars, 6);
      expect(byCode['C']!.b2bCommittedJars, 0);
    });

    test('both endpoints count the same orders: never summed', () async {
      final board = await _board(
        suggestions: const [
          ProductionSuggestion(itemCode: 'A', b2bCommittedQty: 10),
        ],
        items: const [
          DailyPlanItem(itemCode: 'A', itemGroup: 'Jars', b2bCommittedQty: 10),
        ],
      );
      expect(board.rows.single.b2bCommittedJars, 10);
    });

    test('a part jar rounds up', () {
      expect(
        const PlanRow(
          itemCode: 'A',
          itemName: 'A',
          itemGroup: 'Jars',
          b2bCommittedQty: 2.5,
        ).b2bCommittedJars,
        3,
      );
    });
  });

  group('PlanJarRow', () {
    testWidgets('shows "B2B orders" when there is confirmed demand', (
      tester,
    ) async {
      await tester.pumpWidget(
        _row(
          const PlanRow(
            itemCode: 'TIR-L',
            itemName: 'Tiramisu Large',
            itemGroup: 'Jars',
            b2bCommittedQty: 24,
          ),
        ),
      );
      expect(find.byKey(const ValueKey('plan-b2b-demand')), findsOneWidget);
      expect(find.text('B2B orders: 24'), findsOneWidget);
    });

    testWidgets('nothing when there is none (or an older server)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _row(
          const PlanRow(
            itemCode: 'TIR-L',
            itemName: 'Tiramisu Large',
            itemGroup: 'Jars',
          ),
        ),
      );
      expect(find.byKey(const ValueKey('plan-b2b-demand')), findsNothing);
    });
  });
}
