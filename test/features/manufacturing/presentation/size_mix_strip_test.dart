import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/manufacturing/data/models/production_suggestion.dart';
import 'package:jarz_pos/src/features/manufacturing/presentation/widgets/size_mix_strip.dart';

Widget _host(List<SizeMixEntry> e, {Locale locale = const Locale('en')}) =>
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: SizeMixStrip(entries: e)),
    );

void main() {
  test('parses present, absent and malformed size_mix_14d', () {
    final present = ProductionSuggestionsPage.fromJson({
      'size_mix_14d': [
        {'size': 'Medium', 'sold': 1650, 'made': 1410},
        {'size': 'Large', 'sold': 930},
        'junk',
      ],
    });
    expect(present.sizeMix14d.length, 1);
    expect(present.sizeMix14d.first.isUnder, isTrue);
    expect(ProductionSuggestionsPage.fromJson({}).sizeMix14d, isEmpty);
    expect(
      ProductionSuggestionsPage.fromJson({'size_mix_14d': null}).sizeMix14d,
      isEmpty,
    );
  });

  testWidgets('hidden when empty', (t) async {
    await t.pumpWidget(_host(const []));
    expect(find.byKey(const ValueKey('size-mix-strip')), findsNothing);
  });

  testWidgets('under cue', (t) async {
    await t.pumpWidget(_host(const [
      SizeMixEntry(size: 'Medium', sold: 1000, made: 850),
    ]));
    expect(find.text('Last 14 days — sold vs made'), findsOneWidget);
    expect(find.text('Medium: sold 1000 · made 850'), findsOneWidget);
    expect(find.text('Medium: making 15% less than you sell'), findsOneWidget);
  });

  testWidgets('over cue and on-target no cue', (t) async {
    await t.pumpWidget(_host(const [
      SizeMixEntry(size: 'Large', sold: 1000, made: 1200),
      SizeMixEntry(size: 'Medium', sold: 1000, made: 1050),
    ]));
    expect(find.text('Large: making 20% more than you sell'), findsOneWidget);
    expect(find.textContaining('Medium: making'), findsNothing);
  });

  testWidgets('arabic renders under RTL', (t) async {
    await t.pumpWidget(_host(const [
      SizeMixEntry(size: 'Medium', sold: 1000, made: 800),
    ], locale: const Locale('ar')));
    expect(find.textContaining('وسط'), findsWidgets);
  });
}
