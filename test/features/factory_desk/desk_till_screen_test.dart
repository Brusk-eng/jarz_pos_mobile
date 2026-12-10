// The Factory Desk till (topic factory-desk): no shift on the desk, a weekly
// count instead. Status (balance, last count, days since), a count with
// expected vs counted and a confirm, the sign of the difference, history.
library;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/factory_desk/data/factory_desk_repository.dart';
import 'package:jarz_pos/src/features/factory_desk/models/desk_till_models.dart';
import 'package:jarz_pos/src/features/factory_desk/presentation/desk_till_screen.dart';
import 'package:jarz_pos/src/features/factory_desk/state/desk_till_providers.dart';
import 'package:jarz_pos/src/features/pos/data/models/factory_fulfilment_config.dart';
import 'package:jarz_pos/src/features/pos/state/factory_fulfilment_providers.dart';

import '../../helpers/mock_services.dart';

class _Recorded {
  _Recorded(this.counted, this.remarks, this.requestId);
  final double counted;
  final String? remarks;
  final String requestId;
}

class _FakeDeskRepository extends FactoryDeskRepository {
  _FakeDeskRepository() : super(Dio());

  DeskTillStatus status = const DeskTillStatus(
    tillAccount: 'Factory Desk - J',
    balance: 1200,
    lastCount: DeskTillLastCount(
      date: '2026-12-03',
      counted: 800,
      difference: -20,
      by: 'Mona',
    ),
    daysSinceCount: 7,
    canCount: true,
  );
  List<DeskTillCount> counts = const [
    DeskTillCount(
      name: 'JTC-0002',
      postingDate: '2026-12-03',
      expected: 820,
      counted: 800,
      difference: -20,
      journalEntry: 'ACC-JV-0042',
      countedBy: 'Mona',
    ),
    DeskTillCount(
      name: 'JTC-0001',
      postingDate: '2026-11-26',
      expected: 500,
      counted: 550,
      difference: 50,
    ),
  ];
  Object? recordError;
  final recorded = <_Recorded>[];

  @override
  Future<DeskTillStatus> getTillStatus() async => status;

  @override
  Future<List<DeskTillCount>> getTillCounts({int limit = 20}) async => counts;

  @override
  Future<void> recordTillCount({
    required double countedAmount,
    String? remarks,
    required String clientRequestId,
  }) async {
    recorded.add(_Recorded(countedAmount, remarks, clientRequestId));
    final error = recordError;
    if (error != null) throw error;
  }
}

String? _textUnder(WidgetTester tester, String key) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(Text),
      ),
    )
    .data;

Future<void> _pump(WidgetTester tester, _FakeDeskRepository repo) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [factoryDeskRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: const DeskTillScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('models', () {
    test('status parses the contract keys; never counted is null', () {
      final status = DeskTillStatus.fromJson({
        'till_account': 'Factory Desk - J',
        'balance': '1200.5',
        'last_count': {
          'date': '2026-12-03',
          'counted': 800,
          'difference': -20,
          'by': 'Mona',
        },
        'days_since_count': 7,
        'can_count': 1,
      });
      expect(status.balance, 1200.5);
      expect(status.lastCount?.difference, -20);
      expect(status.lastCount?.by, 'Mona');
      expect(status.daysSinceCount, 7);
      expect(status.canCount, isTrue);

      final fresh = DeskTillStatus.fromJson({
        'balance': 0,
        'last_count': null,
        'days_since_count': null,
        'can_count': false,
      });
      expect(fresh.lastCount, isNull);
      expect(fresh.daysSinceCount, isNull);
      expect(fresh.canCount, isFalse);
    });

    test('counts list reads bare or wrapped rows', () {
      final row = {
        'name': 'JTC-1',
        'posting_date': '2026-12-03',
        'expected_amount': 820,
        'counted_amount': 800,
        'difference': -20,
        'journal_entry': 'ACC-JV-1',
        'counted_by': 'mona@jarz',
      };
      expect(DeskTillCount.listFrom([row]).single.counted, 800);
      expect(DeskTillCount.listFrom({'counts': [row]}).single.expected, 820);
      expect(DeskTillCount.listFrom(null), isEmpty);
    });

    test('difference is counted minus expected; its sign says over/short', () {
      expect(tillDifference(expected: 1000, counted: 1050), 50);
      expect(tillDifference(expected: 1000, counted: 980.5), -19.5);
      expect(tillDifferenceKind(50), TillDifferenceKind.over);
      expect(tillDifferenceKind(-19.5), TillDifferenceKind.short);
      expect(tillDifferenceKind(0), TillDifferenceKind.exact);
      expect(tillDifferenceKind(0.001), TillDifferenceKind.exact);
    });

    test('amounts typed on an Arabic keyboard parse', () {
      expect(parseTillAmount('1,250.50'), 1250.5);
      expect(parseTillAmount('١٢٥٠٫٥'), 1250.5);
      expect(parseTillAmount('abc'), isNull);
      expect(parseTillAmount('-5'), isNull);
    });

    test('repository posts the count with its request id', () async {
      final dio = MockDio()
        ..setResponse(
          '/api/method/jarz_pos.api.factory_desk.record_desk_till_count',
          createSuccessResponse(data: {'name': 'JTC-3'}),
        );
      await FactoryDeskRepository(dio).recordTillCount(
        countedAmount: 950,
        remarks: '  weekly  ',
        clientRequestId: 'req-1',
      );
      expect(dio.requestLog.single['data'], {
        'counted_amount': 950.0,
        'remarks': 'weekly',
        'client_request_id': 'req-1',
      });
    });
  });

  group('DeskTillScreen', () {
    testWidgets('shows balance, last count, days since and history', (
      tester,
    ) async {
      await _pump(tester, _FakeDeskRepository());

      expect(find.text('Factory Desk till'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('desk-till-balance')),
        findsOneWidget,
      );
      expect(find.textContaining('1,200.00'), findsWidgets);
      expect(find.byKey(const ValueKey('desk-till-last-count')), findsOneWidget);
      expect(find.textContaining('by Mona'), findsOneWidget);
      expect(find.text('7 days since the last count'), findsOneWidget);
      // History: one short count, one over.
      expect(find.byKey(const ValueKey('desk-till-count-JTC-0002')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('desk-till-count-JTC-0001')),
          findsOneWidget);
      expect(find.textContaining('Short by'), findsWidgets);
      expect(find.textContaining('Over by'), findsOneWidget);
      expect(find.text('ACC-JV-0042'), findsOneWidget);
    });

    testWidgets('a never-counted till says so', (tester) async {
      final repo = _FakeDeskRepository()
        ..status = const DeskTillStatus(balance: 300, canCount: true)
        ..counts = const [];
      await _pump(tester, repo);

      expect(find.byKey(const ValueKey('desk-till-never-counted')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('desk-till-days-since')), findsNothing);
      expect(find.byKey(const ValueKey('desk-till-no-counts')), findsOneWidget);
    });

    testWidgets('a count shows the difference and posts after a confirm', (
      tester,
    ) async {
      final repo = _FakeDeskRepository();
      await _pump(tester, repo);

      await tester.enterText(
        find.byKey(const ValueKey('desk-till-counted-field')),
        '1150',
      );
      await tester.pump();
      // Live: 1150 counted against 1200 expected is 50 short.
      final live = _textUnder(tester, 'desk-till-live-difference');
      expect(live, contains('Short by'));
      expect(live, contains('50.00'));

      await tester.tap(find.byKey(const ValueKey('desk-till-record')));
      await tester.pumpAndSettle();
      // Nothing is posted before the confirm, which repeats both figures.
      expect(repo.recorded, isEmpty);
      expect(find.text('Record this count?'), findsOneWidget);
      expect(
        _textUnder(tester, 'desk-till-confirm-difference'),
        contains('Short by'),
      );

      await tester.tap(find.byKey(const ValueKey('desk-till-confirm')));
      await tester.pumpAndSettle();

      expect(repo.recorded.single.counted, 1150);
      expect(repo.recorded.single.requestId, isNotEmpty);
      expect(find.text('Till count recorded'), findsOneWidget);
    });

    testWidgets('counting more than expected reads as over', (tester) async {
      await _pump(tester, _FakeDeskRepository());
      await tester.enterText(
        find.byKey(const ValueKey('desk-till-counted-field')),
        '1300',
      );
      await tester.pump();
      final live = _textUnder(tester, 'desk-till-live-difference');
      expect(live, contains('Over by'));
      expect(live, contains('100.00'));

      await tester.enterText(
        find.byKey(const ValueKey('desk-till-counted-field')),
        '1200',
      );
      await tester.pump();
      expect(
        _textUnder(tester, 'desk-till-live-difference'),
        'Matches the books',
      );
    });

    testWidgets('a refusal shows the server message and keeps the request id', (
      tester,
    ) async {
      final repo = _FakeDeskRepository()
        ..recordError = Exception('Count already recorded today.');
      await _pump(tester, repo);

      for (var attempt = 0; attempt < 2; attempt++) {
        await tester.enterText(
          find.byKey(const ValueKey('desk-till-counted-field')),
          '1200',
        );
        await tester.tap(find.byKey(const ValueKey('desk-till-record')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('desk-till-confirm')));
        await tester.pumpAndSettle();
      }

      expect(find.text('Count already recorded today.'), findsOneWidget);
      expect(repo.recorded, hasLength(2));
      // A retry of the same count is idempotent on the server.
      expect(repo.recorded[0].requestId, repo.recorded[1].requestId);
    });

    testWidgets('an empty amount is refused before any confirm', (
      tester,
    ) async {
      final repo = _FakeDeskRepository();
      await _pump(tester, repo);
      await tester.tap(find.byKey(const ValueKey('desk-till-record')));
      await tester.pumpAndSettle();
      expect(find.text('Enter the amount you counted.'), findsOneWidget);
      expect(find.text('Record this count?'), findsNothing);
      expect(repo.recorded, isEmpty);
    });

    testWidgets('without can_count there is no count form', (tester) async {
      final repo = _FakeDeskRepository()
        ..status = const DeskTillStatus(balance: 1200, canCount: false);
      await _pump(tester, repo);
      expect(find.byKey(const ValueKey('desk-till-count-card')), findsNothing);
      expect(find.byKey(const ValueKey('desk-till-cannot-count')),
          findsOneWidget);
    });
  });

  group('menu entry', () {
    test('only when the desk is on and the server says can_count', () async {
      Future<bool> visible({
        required bool deskEnabled,
        required bool canCount,
      }) async {
        final repo = _FakeDeskRepository()
          ..status = DeskTillStatus(canCount: canCount);
        final container = ProviderContainer(
          overrides: [
            factoryDeskRepositoryProvider.overrideWithValue(repo),
            factoryFulfilmentConfigProvider.overrideWith(
              (ref) async => FactoryFulfilmentConfig(
                deskSupported: true,
                deskEnabled: deskEnabled,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.listen(deskTillMenuVisibleProvider, (_, _) {});
        await container.read(factoryFulfilmentConfigProvider.future);
        await container.read(deskTillStatusProvider.future);
        await Future<void>.delayed(Duration.zero);
        return container.read(deskTillMenuVisibleProvider);
      }

      expect(await visible(deskEnabled: true, canCount: true), isTrue);
      expect(await visible(deskEnabled: true, canCount: false), isFalse);
      expect(await visible(deskEnabled: false, canCount: true), isFalse);
    });
  });
}
