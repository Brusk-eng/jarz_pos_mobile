import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/inventory_count_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/production_draft_card.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/stock_transfer_draft_card.dart';
import 'package:jarz_pos/src/features/purchase/data/purchase_service.dart';

class _FakePurchaseService extends PurchaseService {
  _FakePurchaseService() : super(Dio());

  @override
  Future<Map<String, dynamic>> getItemDetails(String itemCode) async => {
    'item_code': itemCode,
    'stock_uom': 'Kg',
    'uoms': [
      {'uom': 'Kg', 'conversion_factor': 1},
    ],
  };
}

Widget _host(Widget child, {String locale = 'en'}) => ProviderScope(
  overrides: [
    purchaseServiceProvider.overrideWithValue(_FakePurchaseService()),
  ],
  child: MaterialApp(
    locale: Locale(locale),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: child,
      ),
    ),
  ),
);

void _bigScreen(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2800);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

Map<String, dynamic> _batchLine() => {
  'item_code': 'Butter Biscuit',
  'item_name': 'Butter Biscuit',
  'qty': 27.348,
  'stock_uom': 'Kg',
  'batches': 2,
  'batch_qty': 13.674,
  'batch_uom': 'Kg',
  'confidence': 'high',
};

Finder _field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextField),
);

void main() {
  group('models', () {
    test('production line parses batches and keeps old drafts working', () {
      final l = ProductionDraftLine.fromJson(_batchLine());
      expect(l.batches, 2);
      expect(l.batchQty, 13.674);
      expect(l.batchUom, 'Kg');
      expect(l.hasBatchSize, isTrue);
      expect(l.toJson()['batches'], 2);
      expect(l.toJson()['batch_qty'], 13.674);

      final old = ProductionDraftLine.fromJson({
        'item_code': 'X',
        'qty': 3,
        'stock_uom': 'Nos',
      });
      expect(old.batches, isNull);
      expect(old.hasBatchSize, isFalse);
      expect(old.toJson().containsKey('batches'), isFalse);
      expect(old.toJson().containsKey('batch_qty'), isFalse);
    });

    test('batches drive qty; typing qty clears the link', () {
      final l = ProductionDraftLine.fromJson(_batchLine());
      final three = l.withBatches(3);
      expect(three.qty, 41.022);
      expect(three.batches, 3);
      final typed = three.copyWith(qty: 27);
      expect(typed.batches, isNull);
      expect(typed.batchesApprox, isTrue);
      expect(typed.batchesShown, closeTo(1.9745, 1e-3));
      expect(typed.toJson().containsKey('batches'), isFalse);
      expect(typed.toJson()['batch_qty'], 13.674);
    });

    test('line units parse, round trip, and follow a unit change', () {
      final json = {
        'item_code': 'Butter',
        'qty': 3,
        'uom': 'Box',
        'available_qty': 20,
        'stock_uom': 'Kg',
        'conversion_factor': 5,
        'stock_qty': 15,
        'uom_options': [
          {'uom': 'Kg', 'factor': 1},
          {'uom': 'Box', 'factor': 5},
          {'uom': 'Gram', 'factor': 0.001},
        ],
        'confidence': 'high',
      };
      final l = StockTransferLine.fromJson(json);
      expect(l.units.stockUom, 'Kg');
      expect(l.units.conversionFactor, 5);
      expect(l.units.options.length, 3);
      expect(l.stockQty, 15);
      expect(l.exceedsAvailable, isFalse);
      final out = l.toJson();
      expect(out['conversion_factor'], 5);
      expect((out['uom_options'] as List).length, 3);
      // 5 boxes = 25 Kg > 20 Kg available.
      expect(l.copyWith(qty: 5).exceedsAvailable, isTrue);
      // Switching to Gram: 3000 g = 3 Kg.
      final g = l.copyWith(qty: 3000, uom: 'Gram');
      expect(g.units.conversionFactor, 0.001);
      expect(g.exceedsAvailable, isFalse);
    });

    test('lines without unit fields behave as before', () {
      final l = StockTransferLine.fromJson({
        'item_code': 'A',
        'qty': 40,
        'uom': 'Nos',
        'available_qty': 31,
      });
      expect(l.units.isEmpty, isTrue);
      expect(l.exceedsAvailable, isTrue);
      expect(l.toJson().containsKey('stock_uom'), isFalse);
      expect(l.toJson().containsKey('uom_options'), isFalse);
      for (final j in [
        InventoryCountDraftLine.fromJson({'item_code': 'A'}),
        PurchaseRequestLine.fromJson({'item_code': 'A'}),
        PurchaseDraftLine.fromJson({'item_code': 'A'}),
      ]) {
        expect((j as dynamic).units.isEmpty, isTrue);
      }
    });

    test('bootstrap count_warehouses present and absent', () {
      final b = AssistantBootstrap.fromJson({
        'kinds': {'inventory_count': true},
        'pos_profiles': [],
        'count_warehouses': [
          {'warehouse': 'Finished Goods - J', 'label': 'Factory'},
          {'warehouse': ''},
        ],
      });
      expect(b.countWarehouses.length, 1);
      expect(b.countWarehouses.first.label, 'Factory');
      final none = AssistantBootstrap.fromJson({
        'kinds': {},
        'pos_profiles': [],
      });
      expect(none.countWarehouses, isEmpty);
    });
  });

  for (final locale in ['en', 'ar']) {
    testWidgets('production card links batches and qty ($locale)', (
      tester,
    ) async {
      _bigScreen(tester);
      var draft = ProductionDraft.fromJson({
        'lines': [_batchLine()],
      });
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => ProductionDraftCard(
              draft: draft,
              onChanged: (d) => setState(() => draft = d),
            ),
          ),
          locale: locale,
        ),
      );
      await tester.pumpAndSettle();
      final id = draft.lines[0].id;
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ProductionDraftCard)),
      );
      expect(find.text(l10n.assistantBatchesLabel), findsOneWidget);
      expect(
        find.text(l10n.assistantBatchSize('13.674', 'Kg')),
        findsOneWidget,
      );

      await tester.enterText(_field('prod-batches-$id'), '3');
      await tester.pump();
      expect(draft.lines[0].batches, 3);
      expect(draft.lines[0].qty, 41.022);

      await tester.enterText(_field('prod-qty-$id'), '27');
      await tester.pump();
      expect(draft.lines[0].qty, 27);
      expect(draft.lines[0].batches, isNull);
      expect(
        find.textContaining(l10n.assistantApproxBatches('1.97')),
        findsOneWidget,
      );
    });
  }

  testWidgets('production card without a batch size has no batches field', (
    tester,
  ) async {
    _bigScreen(tester);
    final draft = ProductionDraft.fromJson({
      'lines': [
        {'item_code': 'JAR', 'qty': 30, 'stock_uom': 'Nos'},
      ],
    });
    await tester.pumpWidget(
      _host(ProductionDraftCard(draft: draft, onChanged: (_) {})),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey('prod-batches-${draft.lines[0].id}')),
      findsNothing,
    );
  });

  testWidgets('count card: warehouse picker from count_warehouses', (
    tester,
  ) async {
    _bigScreen(tester);
    var draft = InventoryCountDraft.fromJson({
      'pos_profile': null,
      'warehouse': 'Finished Goods - J',
      'posting_date': '2026-12-04',
      'lines': [
        {
          'item_code': 'Butter',
          'counted_qty': 4,
          'uom': 'Box',
          'current_qty': 12.5,
          'stock_uom': 'Kg',
          'confidence': 'high',
        },
      ],
    });
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setState) => InventoryCountDraftCard(
            draft: draft,
            posProfiles: const [
              AssistantPosProfile(name: 'Dokki', warehouse: 'Dokki - J'),
            ],
            countWarehouses: const [
              AssistantWarehouseOption(
                warehouse: 'Finished Goods - J',
                label: 'Factory',
              ),
              AssistantWarehouseOption(
                warehouse: 'Raw Material - J',
                label: 'Raw materials',
              ),
              AssistantWarehouseOption(warehouse: 'Dokki - J', label: 'Dokki'),
            ],
            onChanged: (d) => setState(() => draft = d),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(InventoryCountDraftCard)),
    );
    // The branch dropdown is replaced by the warehouse picker.
    expect(find.text(l10n.assistantBranchLabel), findsNothing);
    expect(find.text(l10n.assistantWarehouseLabel), findsOneWidget);
    // Current quantity is labelled with the stock unit, not the counted one.
    expect(
      find.text('${l10n.assistantInStockUom('Kg')}: 12.5'),
      findsOneWidget,
    );

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Raw materials').last);
    await tester.pumpAndSettle();
    expect(draft.warehouse, 'Raw Material - J');
    expect(draft.posProfile, isNull);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dokki').last);
    await tester.pumpAndSettle();
    expect(draft.warehouse, 'Dokki - J');
    expect(draft.posProfile, 'Dokki');
  });

  testWidgets('count card falls back to branches without count_warehouses', (
    tester,
  ) async {
    _bigScreen(tester);
    final draft = InventoryCountDraft.fromJson({
      'pos_profile': 'Dokki',
      'warehouse': 'Dokki - J',
      'lines': [
        {'item_code': 'A', 'counted_qty': 1, 'uom': 'Nos', 'current_qty': 3},
      ],
    });
    await tester.pumpWidget(
      _host(
        InventoryCountDraftCard(
          draft: draft,
          posProfiles: const [
            AssistantPosProfile(name: 'Dokki', warehouse: 'Dokki - J'),
          ],
          onChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(InventoryCountDraftCard)),
    );
    expect(find.text(l10n.assistantBranchLabel), findsOneWidget);
    expect(find.text('${l10n.assistantCurrentQty('3')} Nos'), findsOneWidget);
  });

  testWidgets('transfer card compares in stock units and labels availability', (
    tester,
  ) async {
    _bigScreen(tester);
    var draft = StockTransferDraft.fromJson({
      'from_warehouse': 'Factory - J',
      'to_warehouse': 'Dokki - J',
      'lines': [
        {
          'item_code': 'Butter',
          'qty': 3,
          'uom': 'Box',
          'available_qty': 20,
          'stock_uom': 'Kg',
          'conversion_factor': 5,
          'uom_options': [
            {'uom': 'Kg', 'factor': 1},
            {'uom': 'Box', 'factor': 5},
          ],
          'confidence': 'high',
        },
      ],
    });
    await tester.pumpWidget(
      _host(
        StatefulBuilder(
          builder: (context, setState) => StockTransferDraftCard(
            draft: draft,
            options: const AssistantTransferOptions(
              from: [
                AssistantWarehouseOption(
                  warehouse: 'Factory - J',
                  label: 'Factory',
                ),
              ],
              to: [
                AssistantWarehouseOption(
                  warehouse: 'Dokki - J',
                  label: 'Dokki',
                ),
              ],
            ),
            onChanged: (d) => setState(() => draft = d),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(StockTransferDraftCard)),
    );
    expect(find.text(l10n.assistantAvailableQty('20 Kg')), findsOneWidget);
    expect(find.text(l10n.assistantQtyOverAvailable), findsNothing);
    await tester.enterText(_field('st-qty-${draft.lines[0].id}'), '5');
    await tester.pump();
    expect(find.text(l10n.assistantQtyOverAvailable), findsOneWidget);
  });

  group('unknown counted qty', () {
    test('null stays null, blocks completion, zero stays valid', () {
      final l = InventoryCountDraftLine.fromJson({
        'item_code': 'Butter',
        'counted_qty': null,
        'uom': 'Kg',
        'ask_unit': 'How many Kg in one carton?',
        'entered_qty': 3,
        'entered_uom': 'carton',
      });
      expect(l.countedQty, isNull);
      expect(l.isComplete, isFalse);
      expect(l.askUnit, 'How many Kg in one carton?');
      expect(l.enteredQty, 3);
      expect(l.enteredUom, 'carton');
      expect(l.toJson()['counted_qty'], isNull);
      expect(l.toJson()['entered_uom'], 'carton');
      final d = InventoryCountDraft(warehouse: 'W - J', lines: [l]);
      expect(d.isComplete, isFalse);
      expect(l.copyWith(countedQty: 0).isComplete, isTrue);
      expect(l.copyWith(countedQty: 0).toJson()['counted_qty'], 0);
      expect(
        l.copyWith(countedQty: 2).copyWith(clearCountedQty: true).countedQty,
        isNull,
      );
      // Absent key is unknown too, never a silent zero.
      expect(
        InventoryCountDraftLine.fromJson({'item_code': 'A'}).countedQty,
        isNull,
      );
    });

    test('other kinds: unknown unit qty 0 is not complete', () {
      expect(
        PurchaseDraftLine.fromJson({'item_code': 'A', 'qty': 0}).isComplete,
        isFalse,
      );
      expect(
        PurchaseRequestLine.fromJson({'item_code': 'A', 'qty': 0}).isComplete,
        isFalse,
      );
      expect(
        StockTransferLine.fromJson({'item_code': 'A', 'qty': 0}).isComplete,
        isFalse,
      );
      expect(
        ProductionDraftLine.fromJson({'item_code': 'A', 'qty': 0}).isComplete,
        isFalse,
      );
    });

    testWidgets('count card shows an empty field, heard hint, and refills', (
      tester,
    ) async {
      _bigScreen(tester);
      var draft = InventoryCountDraft.fromJson({
        'warehouse': 'Dokki - J',
        'lines': [
          {
            'item_code': 'Butter',
            'counted_qty': null,
            'uom': 'Kg',
            'ask_unit': 'How many Kg in one carton?',
            'entered_qty': 3,
            'entered_uom': 'carton',
          },
        ],
      });
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => InventoryCountDraftCard(
              draft: draft,
              posProfiles: const [],
              onChanged: (d) => setState(() => draft = d),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final id = draft.lines[0].id;
      final l10n = AppLocalizations.of(
        tester.element(find.byType(InventoryCountDraftCard)),
      );
      expect(
        tester.widget<TextField>(_field('cnt-qty-$id')).controller!.text,
        '',
      );
      expect(find.text(l10n.assistantHeard('3 carton')), findsOneWidget);
      expect(find.text('How many Kg in one carton?'), findsOneWidget);
      expect(draft.isComplete, isFalse);

      await tester.enterText(_field('cnt-qty-$id'), '0');
      await tester.pump();
      expect(draft.lines[0].countedQty, 0);
      expect(draft.isComplete, isTrue);

      await tester.enterText(_field('cnt-qty-$id'), '');
      await tester.pump();
      expect(draft.lines[0].countedQty, isNull);
      expect(draft.isComplete, isFalse);
    });
  });
}
