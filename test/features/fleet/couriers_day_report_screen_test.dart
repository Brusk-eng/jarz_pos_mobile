import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/fleet/data/fleet_repository.dart';
import 'package:jarz_pos/src/features/fleet/presentation/courier_tracking_labels.dart';
import 'package:jarz_pos/src/features/fleet/presentation/screens/couriers_day_report_screen.dart';

import 'fake_courier_tracking_repository.dart';

final _day = DateTime(2026, 12, 3);
final _labels = CourierTrackingLabels.forLanguage('en');
AppLocalizations _en() => lookupAppLocalizations(const Locale('en'));

const _rows = [
  {
    'party_type': 'Employee',
    'party': 'HR-EMP-1',
    'party_name': 'Ahmed',
    'branch': 'Nasr city',
    'delivered': 4,
    'failed': 1,
    'out': 0,
    'distance_m': 15200,
    'first': '2026-12-03 09:00:00',
    'last': '2026-12-03 17:00:00',
    'moving_seconds': 7200,
    'stationary_seconds': 3600,
    'alerts': {'Speeding': 2},
  },
  {
    'party_type': 'Employee',
    'party': 'HR-EMP-2',
    'party_name': 'Mona',
    'branch': 'Nasr city',
    'delivered': 9,
    'failed': 0,
    'out': 2,
    'distance_m': 20000,
    'moving_seconds': 9000,
    'stationary_seconds': 1800,
  },
];

/// Pumps the report inside a real GoRouter so tapping a card can be checked
/// against the route it opens.
Future<GoRouter> _pump(
  WidgetTester tester, {
  required FleetRepository repository,
  bool canView = true,
  Locale locale = const Locale('en'),
  Size size = const Size(420, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => CouriersDayReportScreen(initialDate: _day),
      ),
      GoRoute(
        path: '/fleet/day',
        builder: (_, state) => Scaffold(
          body: Text('replay ${state.uri.query}'),
        ),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fleetRepositoryProvider.overrideWithValue(repository),
        canViewLiveCourierMapProvider.overrideWithValue(canView),
      ],
      child: MaterialApp.router(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
  return router;
}

void main() {
  testWidgets('one card per courier, most delivered first', (tester) async {
    final repository = FakeCourierTrackingRepository(summaryJson: _rows);
    await _pump(tester, repository: repository);

    expect(repository.summaryCalls, [_day]);
    expect(find.byType(CourierDayCard), findsNWidgets(2));
    final mona = tester.getTopLeft(find.text('Mona')).dy;
    final ahmed = tester.getTopLeft(find.text('Ahmed')).dy;
    expect(mona, lessThan(ahmed));
    expect(find.text(_labels.km(15200)), findsOneWidget);
    expect(
      find.text('${_en().courierAlertTypeSpeeding} · 2'),
      findsOneWidget,
    );
    expect(find.text(_labels.noAlerts), findsOneWidget); // Mona's card
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a card opens that courier\'s day replay', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(summaryJson: _rows);
    await _pump(tester, repository: repository);

    await tester.tap(find.text('Ahmed'));
    await tester.pumpAndSettle();

    final text = tester.widget<Text>(find.textContaining('replay ')).data!;
    final query = Uri.splitQueryString(text.substring('replay '.length));
    expect(query['party_type'], 'Employee');
    expect(query['party'], 'HR-EMP-1');
    expect(query['date'], '2026-12-03');
    expect(query['name'], 'Ahmed');
  });

  testWidgets('the previous-day arrow re-reads that day', (tester) async {
    final repository = FakeCourierTrackingRepository(summaryJson: _rows);
    await _pump(tester, repository: repository);

    await tester.tap(find.byTooltip(_labels.previousDay));
    await tester.pump();
    await tester.pump();
    expect(repository.summaryCalls.last, DateTime(2026, 12, 2));
  });

  testWidgets('an empty day says nobody worked', (tester) async {
    final repository = FakeCourierTrackingRepository(summaryJson: const []);
    await _pump(tester, repository: repository);
    expect(find.text(_labels.noCouriersForDay), findsOneWidget);
  });

  testWidgets('a failure offers a retry that re-reads', (tester) async {
    final repository = FakeCourierTrackingRepository(
      summaryJson: _rows,
      summaryError: Exception('boom'),
    );
    await _pump(tester, repository: repository);
    expect(find.text(_labels.loadDayFailed), findsOneWidget);

    repository.summaryError = null;
    await tester.tap(find.text(_en().commonRetry));
    await tester.pump();
    await tester.pump();
    expect(find.byType(CourierDayCard), findsNWidgets(2));
  });

  testWidgets('a non-manager never reaches the endpoint', (tester) async {
    final repository = FakeCourierTrackingRepository(summaryJson: _rows);
    await _pump(tester, repository: repository, canView: false);
    expect(find.text(_en().fleetForbiddenTitle), findsOneWidget);
    expect(repository.summaryCalls, isEmpty);
  });

  testWidgets('desktop width lays cards side by side, Arabic is RTL', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(summaryJson: _rows);
    await _pump(
      tester,
      repository: repository,
      locale: const Locale('ar'),
      size: const Size(1280, 800),
    );
    final cards = find.byType(CourierDayCard);
    expect(cards, findsNWidgets(2));
    expect(
      tester.getTopLeft(cards.first).dy,
      tester.getTopLeft(cards.last).dy,
    );
    expect(
      Directionality.of(tester.element(cards.first)),
      TextDirection.rtl,
    );
    expect(tester.takeException(), isNull);
  });
}
