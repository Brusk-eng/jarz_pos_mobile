import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_repository.dart';
import 'package:jarz_pos/src/features/assistant/presentation/assistant_screen.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/shortage_fix_panel.dart';
import 'package:jarz_pos/src/features/assistant/state/assistant_notifier.dart';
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

  group('shortage fix (v6)', () {
    Map<String, dynamic> fixJson({bool enabled = false}) => {
      'enabled': enabled,
      'items': [
        {
          'item_code': 'Blueberry mix',
          'item_name': 'Blueberry mix',
          'uom': 'Kg',
          'warehouse': 'Raw Material - J',
          'required': 5,
          'available': 2.23,
          'missing': 2.77,
          'method': 'make',
          'allowed': ['make', 'count'],
          'bom_name': 'BOM-1',
          'batch_qty': 2,
          'blocked': null,
          'raw': [
            {
              'item_code': 'Blueberry',
              'item_name': 'Blueberries',
              'uom': 'Kg',
              'missing': 1.25,
              'method': 'count',
            },
          ],
        },
        {
          'item_code': 'Label',
          'uom': 'Nos',
          'missing': 4,
          'method': 'count',
          'allowed': ['count'],
          'blocked': 'needs a manager',
        },
      ],
      'choices': {},
    };

    Map<String, dynamic> prodJson(Map<String, dynamic>? fix) => {
      'lines': [
        {'item_code': 'JAR', 'qty': 30, 'stock_uom': 'Nos'},
      ],
      if (fix != null) 'shortage_fix': fix,
    };

    test('parses with and without shortage_fix', () {
      final d = ProductionDraft.fromJson(prodJson(fixJson()));
      final fix = d.shortageFix!;
      expect(fix.enabled, isFalse);
      expect(fix.items.length, 2);
      expect(fix.items[0].method, 'make');
      expect(fix.items[0].batches, closeTo(1.385, 1e-3));
      expect(fix.items[0].raw.single.method, 'count');
      expect(fix.items[1].isBlocked, isTrue);
      final none = ProductionDraft.fromJson(prodJson(null));
      expect(none.shortageFix, isNull);
      expect(none.toJson().containsKey('shortage_fix'), isFalse);
    });

    test('parses the final backend shape (blocked_make, times, flags)', () {
      final fix = AssistantShortageFix.tryParse({
        'enabled': true,
        'production_at': '2026-12-03 12:00:00',
        'base_at': '2026-12-03 11:50:00',
        'can_make': false,
        'can_count': true,
        'items': [
          {
            'item_code': 'BLUE',
            'missing': 2.77,
            'method': 'count',
            'allowed': ['make', 'count'],
            'blocked_make': true,
            'batch_qty': 1.4,
          },
        ],
      })!;
      expect(fix.productionAt, '2026-12-03 12:00:00');
      expect(fix.baseAt, '2026-12-03 11:50:00');
      expect(fix.canMake, isFalse);
      expect(fix.items.single.blockedMake, isTrue);
      expect(fix.items.single.batches, closeTo(1.979, 1e-3));
    });

    test('choice round trip sends only enabled and choices', () {
      var d = ProductionDraft.fromJson(prodJson(fixJson()));
      d = d.copyWith(
        shortageFix: d.shortageFix!
            .withChoice('Blueberry mix', 'count')
            .copyWith(enabled: true),
      );
      final sent = d.toJson()['shortage_fix'] as Map;
      expect(sent.keys.toSet(), {'enabled', 'choices'});
      expect(sent['enabled'], true);
      expect(sent['choices'], {'Blueberry mix': 'count', 'Label': 'count'});
      // A choice the server does not allow is ignored.
      final bad = d.shortageFix!.withChoice('Label', 'make');
      expect(bad.methodFor(bad.items[1]), 'count');
    });

    test('top-level shortage_fix on a failed request lands in the draft', () {
      final r = AssistantInterpretResult.fromJson({
        'request': 'AST-9',
        'kind': 'production',
        'status': 'Failed',
        'draft': prodJson(null),
        'shortage_fix': fixJson(),
      });
      expect((r.draft as ProductionDraft).shortageFix!.items.length, 2);
    });

    testWidgets('panel switches method and the switch', (tester) async {
      _bigScreen(tester);
      var fix = AssistantShortageFix.tryParse(fixJson())!;
      await tester.pumpWidget(
        _host(
          StatefulBuilder(
            builder: (context, setState) => ShortageFixPanel(
              fix: fix,
              onChanged: (f) => setState(() => fix = f),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(ShortageFixPanel)),
      );
      expect(find.text(l10n.assistantShortageTitle), findsOneWidget);
      expect(
        find.byKey(const ValueKey('shortage-raw-Blueberry')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('shortage-blocked-Label')),
        findsOneWidget,
      );
      expect(
        find.textContaining(l10n.assistantApproxBatches('1.39')),
        findsOneWidget,
      );

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('shortage-method-Blueberry mix')),
          matching: find.text(l10n.assistantShortageCount),
        ),
      );
      await tester.pumpAndSettle();
      expect(fix.methodFor(fix.items[0]), 'count');
      expect(
        find.byKey(const ValueKey('shortage-raw-Blueberry')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('shortage-switch')));
      await tester.pumpAndSettle();
      expect(fix.enabled, isTrue);
    });

    testWidgets('failed card: Fix and try again sends enabled=true', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 4200);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final repo = _ShortRepo(prodJson(fixJson()));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            assistantNotifierProvider.overrideWith(
              (ref) => AssistantNotifier(repo),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AssistantScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(AssistantScreen)),
      );
      await tester.enterText(find.byType(TextField).last, 'made jars');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send));
      await tester.pumpAndSettle();

      // First confirm fails on the shortage with the switch still off.
      expect(find.text(l10n.commonConfirm), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('confirm-0')));
      await tester.pumpAndSettle();
      expect(repo.sent.single['shortage_fix']['enabled'], false);
      expect(find.text(l10n.assistantFixAndRetry), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('confirm-0')));
      await tester.pumpAndSettle();
      expect(repo.sent.length, 2);
      expect(repo.sent.last['shortage_fix']['enabled'], true);
      expect(repo.sent.last['shortage_fix']['choices'], {
        'Blueberry mix': 'make',
        'Label': 'count',
      });
    });
  });
}

class _ShortRepo extends AssistantRepository {
  _ShortRepo(this.draft) : super(Dio());

  final Map<String, dynamic> draft;
  final sent = <Map<String, dynamic>>[];

  @override
  Future<AssistantInterpretResult> interpret({
    String? text,
    String? audioData,
    String? audioMime,
    String? imageData,
    String? imageMime,
    String? kind,
    String? posProfile,
    String? followUpOf,
    String? thread,
    List<AssistantImageInput>? images,
  }) async => AssistantInterpretResult.fromJson({
    'request': 'AST-1',
    'kind': 'production',
    'draft': draft,
  });

  @override
  Future<AssistantInterpretResult> getRequest(String request) async =>
      AssistantInterpretResult.fromJson({
        'request': request,
        'kind': 'production',
        'status': 'Failed',
        'draft': draft,
      });

  @override
  Future<AssistantConfirmResult> confirm({
    required String request,
    required AssistantDraft draft,
  }) async {
    sent.add(draft.toJson());
    if (sent.length == 1) throw Exception('Combined material shortage');
    return AssistantConfirmResult.fromJson({'ok': true, 'request': request});
  }

  @override
  Future<AssistantBootstrap> bootstrap() async => AssistantBootstrap.fromJson({
    'kinds': {'production': true},
    'pos_profiles': [],
    'today': '2026-12-04',
  });
}
