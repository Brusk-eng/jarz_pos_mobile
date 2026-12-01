import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/stock_transfer/data/stock_handover_models.dart';
import 'package:jarz_pos/src/features/stock_transfer/presentation/widgets/handover_history_sheet.dart';

const _json = {
  'name': 'HND-2026-00025',
  'status': 'Confirmed',
  'kind': 'Handover',
  'from_label': 'Factory',
  'to_label': 'Dokki',
  'complete': true,
  'declared': {
    'by_name': 'Reem',
    'side_label': 'Factory',
    'at': '2026-11-30T14:09:12',
    'items': [
      {'item_code': 'MM', 'item_name': 'Mango Large', 'stock_uom': 'Nos', 'qty': 13.0},
    ],
  },
  'events': [
    {
      'type': 'changed',
      'by_name': 'Hassan',
      'side_label': 'Dokki',
      'at': '2026-11-30T16:44:41',
      'reason': null,
      'lines': [
        {'item_code': 'ML', 'item_name': 'Molten Large', 'stock_uom': 'Nos', 'before': null, 'after': 16.0},
        {'item_code': 'PM', 'item_name': 'Pistachio Medium', 'stock_uom': 'Nos', 'before': 2.0, 'after': null},
        {'item_code': 'MM', 'item_name': 'Mango Large', 'stock_uom': 'Nos', 'before': 13.0, 'after': 10.0},
      ],
    },
    {
      'type': 'confirmed',
      'by_name': 'Kareem',
      'side_label': 'Factory',
      'at': '2026-12-01T00:29:22',
      'reason': null,
      'lines': [],
    },
  ],
  'final': [
    {'item_code': 'ML', 'item_name': 'Molten Large', 'stock_uom': 'Nos', 'declared': null, 'final': 16.0},
    {'item_code': 'MM', 'item_name': 'Mango Large', 'stock_uom': 'Nos', 'declared': 13.0, 'final': 10.0},
  ],
};

void main() {
  group('HandoverHistory.fromJson', () {
    test('parses nulls, added and removed lines', () {
      final h = HandoverHistory.fromJson(Map<String, dynamic>.from(_json));
      expect(h.complete, isTrue);
      expect(h.declared.byName, 'Reem');
      expect(h.declared.items.single.qty, 13.0);
      final lines = h.events.first.lines;
      expect(lines[0].before, isNull);
      expect(lines[0].after, 16.0);
      expect(lines[0].isAdded, isTrue);
      expect(lines[1].isRemoved, isTrue);
      expect(lines[1].after, isNull);
      expect(lines[2].isAdded || lines[2].isRemoved, isFalse);
      expect(h.events.last.type, 'confirmed');
      expect(h.events.last.lines, isEmpty);
      expect(h.finalRows.first.declared, isNull);
      expect(h.finalRows.first.isChanged, isTrue);
      expect(h.finalRows.first.finalQty, 16.0);
    });

    test('complete false and missing pieces do not throw', () {
      final h = HandoverHistory.fromJson({
        'name': 'HND-1',
        'complete': false,
        'declared': null,
        'events': null,
      });
      expect(h.complete, isFalse);
      expect(h.events, isEmpty);
      expect(h.finalRows, isEmpty);
      expect(h.declared.items, isEmpty);
    });
  });

  group('HandoverHistoryContent', () {
    Future<void> pump(WidgetTester tester, HandoverHistory h) {
      return tester.pumpWidget(MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: HandoverHistoryContent(history: h)),
      ));
    }

    testWidgets('shows before/after, tags and the final table', (tester) async {
      await pump(tester, HandoverHistory.fromJson(Map<String, dynamic>.from(_json)));
      expect(find.text('removed'), findsOneWidget);
      expect(find.text('added'), findsOneWidget);
      expect(find.textContaining('— → 16'), findsOneWidget);
      expect(find.textContaining('2 → —'), findsOneWidget);
      expect(find.textContaining('13 → 10'), findsOneWidget);
      expect(find.textContaining('Changed by Hassan (Dokki)'), findsOneWidget);
      expect(find.textContaining('Confirmed by Kareem (Factory)'), findsOneWidget);
      expect(find.textContaining('Declared by Reem (Factory)'), findsOneWidget);
      expect(find.text('Declared vs received'), findsOneWidget);
      expect(find.textContaining('not recorded'), findsNothing);
    });

    testWidgets('incomplete history shows the note', (tester) async {
      await pump(
        tester,
        const HandoverHistory(name: 'HND-2', complete: false),
      );
      expect(find.textContaining('not recorded'), findsOneWidget);
    });
  });
}
