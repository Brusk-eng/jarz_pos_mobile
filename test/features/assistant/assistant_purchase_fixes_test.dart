import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/assistant/data/assistant_models.dart';
import 'package:jarz_pos/src/features/assistant/presentation/widgets/purchase_draft_card.dart';
import 'package:jarz_pos/src/features/purchase/data/purchase_service.dart';

class _FakePurchaseService extends PurchaseService {
  _FakePurchaseService() : super(Dio());

  @override
  Future<Map<String, dynamic>> getItemDetails(String itemCode) async => {
    'stock_uom': 'Kg',
    'uoms': [
      {'uom': 'Kg', 'conversion_factor': 1},
    ],
  };

  @override
  Future<List<Map<String, dynamic>>> getSuppliers(String query) async => [];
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

Map<String, dynamic> _line({Map<String, dynamic> extra = const {}}) => {
  'source_text': 'سكر',
  'item_code': 'SUGAR',
  'item_name': 'Sugar',
  'qty': 20,
  'uom': 'Kg',
  'rate': 35,
  'confidence': 'high',
  ...extra,
};

Future<PurchaseDraft Function()> _pump(
  WidgetTester tester,
  Map<String, dynamic> json, {
  String locale = 'en',
}) async {
  tester.view.physicalSize = const Size(1080, 3000);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  var draft = PurchaseDraft.fromJson(json);
  await tester.pumpWidget(
    _host(
      StatefulBuilder(
        builder: (context, setState) => PurchaseDraftCard(
          draft: draft,
          onChanged: (d) => setState(() => draft = d),
        ),
      ),
      locale: locale,
    ),
  );
  await tester.pumpAndSettle();
  return () => draft;
}

void main() {
  test('new keys round-trip and absent keys stay absent', () {
    final json = {
      'supplier': null,
      'supplier_text': 'Al Amal',
      'supplier_new': true,
      'supplier_from_alias': true,
      'possible_duplicate': {
        'name': 'PINV-1',
        'posting_date': '2026-12-01',
        'grand_total': 500.5,
        'bill_no': 'B1',
      },
      'allow_duplicate': true,
      'lines': [
        _line(
          extra: {
            'vat': 'none',
            'per_unit_qty': 25,
            'per_unit_uom': 'Kg',
            'entered_qty': 2,
            'entered_uom': 'Sack',
            'price_far': true,
            'price_ratio': 12.5,
            'price_checked': true,
          },
        ),
      ],
    };
    final draft = PurchaseDraft.fromJson(json);
    final out = draft.toJson();
    expect(out['supplier_new'], true);
    expect(out['supplier_from_alias'], true);
    expect(out['allow_duplicate'], true);
    expect((out['possible_duplicate'] as Map)['name'], 'PINV-1');
    expect((out['possible_duplicate'] as Map)['grand_total'], 500.5);
    final line = (out['lines'] as List).first as Map;
    expect(line['vat'], 'none');
    expect(line['per_unit_qty'], 25);
    expect(line['per_unit_uom'], 'Kg');
    expect(line['entered_qty'], 2);
    expect(line['entered_uom'], 'Sack');
    expect(line['price_far'], true);
    expect(line['price_ratio'], 12.5);
    expect(line['price_checked'], true);

    final old = PurchaseDraft.fromJson({
      'supplier': 'S',
      'lines': [_line()],
    }).toJson();
    for (final k in [
      'supplier_new',
      'supplier_from_alias',
      'possible_duplicate',
      'allow_duplicate',
    ]) {
      expect(old.containsKey(k), isFalse, reason: k);
    }
    final oldLine = (old['lines'] as List).first as Map;
    for (final k in [
      'vat',
      'per_unit_qty',
      'per_unit_uom',
      'price_far',
      'price_ratio',
      'price_checked',
    ]) {
      expect(oldLine.containsKey(k), isFalse, reason: k);
    }
  });

  test('isComplete honours new supplier, duplicate and far price', () {
    final base = {
      'supplier_text': 'Al Amal',
      'supplier_new': true,
      'lines': [_line()],
    };
    expect(PurchaseDraft.fromJson(base).isComplete, isTrue);
    expect(
      PurchaseDraft.fromJson({
        ...base,
        'possible_duplicate': {'name': 'PINV-1'},
      }).isComplete,
      isFalse,
    );
    expect(
      PurchaseDraft.fromJson({
        ...base,
        'lines': [
          _line(extra: {'price_far': true}),
        ],
      }).isComplete,
      isFalse,
    );
  });

  for (final locale in ['en', 'ar']) {
    testWidgets('VAT selector writes the line vat ($locale)', (tester) async {
      final get = await _pump(tester, {
        'supplier': 'S',
        'vat': 'yes',
        'lines': [_line()],
      }, locale: locale);
      final id = get().lines.first.id;
      final selector = find.byKey(ValueKey('pl-vat-$id'));
      expect(selector, findsOneWidget);
      await tester.tap(
        find.descendant(of: selector, matching: find.text('0%')),
      );
      await tester.pump();
      expect(get().lines.first.vat, 'none');
      await tester.tap(
        find.descendant(of: selector, matching: find.text('14%')),
      );
      await tester.pump();
      expect(get().lines.first.vat, 'yes');
    });
  }

  testWidgets('VAT selector hidden when header vat is not yes', (tester) async {
    await _pump(tester, {
      'supplier': 'S',
      'lines': [_line()],
    });
    expect(find.byType(SegmentedButton<String>), findsNothing);
  });

  testWidgets('price_far checkbox sets price_checked', (tester) async {
    final get = await _pump(tester, {
      'supplier': 'S',
      'lines': [
        _line(extra: {'price_far': true, 'price_ratio': 12}),
      ],
    });
    expect(find.textContaining('12x'), findsOneWidget);
    expect(get().isComplete, isFalse);
    final id = get().lines.first.id;
    await tester.tap(find.byKey(ValueKey('pl-price-ok-$id')));
    await tester.pump();
    expect(get().lines.first.priceChecked, isTrue);
    expect(get().isComplete, isTrue);
  });

  testWidgets('duplicate banner checkbox sets allow_duplicate', (tester) async {
    final get = await _pump(tester, {
      'supplier': 'S',
      'possible_duplicate': {
        'name': 'PINV-9',
        'posting_date': '2026-12-01',
        'grand_total': 1200,
      },
      'lines': [_line()],
    });
    expect(find.textContaining('PINV-9'), findsOneWidget);
    expect(get().isComplete, isFalse);
    await tester.tap(find.byKey(const ValueKey('pi-allow-duplicate')));
    await tester.pump();
    expect(get().allowDuplicate, isTrue);
    expect(get().toJson()['allow_duplicate'], true);
    expect(get().isComplete, isTrue);
  });

  testWidgets('new-supplier option sets supplier_new and clears supplier', (
    tester,
  ) async {
    final get = await _pump(tester, {
      'supplier': 'OLD',
      'supplier_name': 'Old Co',
      'supplier_text': 'Al Amal',
      'lines': [_line()],
    });
    await tester.tap(find.text('Old Co'));
    await tester.pumpAndSettle();
    final option = find.byKey(const ValueKey('pick-new-supplier'));
    expect(option, findsOneWidget);
    expect(find.textContaining('Al Amal'), findsWidgets);
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(get().supplierNew, isTrue);
    expect(get().supplier, isNull);
    expect(get().supplierText, 'Al Amal');
    expect(get().isComplete, isTrue);

    final nameField = find.byKey(const ValueKey('pi-new-supplier-name'));
    expect(nameField, findsOneWidget);
    await tester.enterText(
      find.descendant(of: nameField, matching: find.byType(TextField)),
      'Al Amal Foods',
    );
    await tester.pump();
    expect(get().supplierText, 'Al Amal Foods');
  });

  testWidgets('entered-unit note shows and clears on qty edit', (tester) async {
    final get = await _pump(tester, {
      'supplier': 'S',
      'lines': [
        _line(
          extra: {
            'qty': 5.76,
            'per_unit_qty': 2880,
            'per_unit_uom': 'Gram',
            'entered_qty': 2,
            'entered_uom': 'Carton',
          },
        ),
      ],
    });
    final id = get().lines.first.id;
    expect(find.byKey(ValueKey('pl-entered-$id')), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byKey(ValueKey('pl-qty-$id')),
        matching: find.byType(TextField),
      ),
      '6',
    );
    await tester.pump();
    expect(find.byKey(ValueKey('pl-entered-$id')), findsNothing);
  });
}
