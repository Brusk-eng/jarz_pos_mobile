import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/core/router.dart' show routeObserver;
import 'package:jarz_pos/src/features/fleet/data/fleet_repository.dart';
import 'package:jarz_pos/src/features/fleet/presentation/courier_tracking_labels.dart';
import 'package:jarz_pos/src/features/fleet/presentation/screens/courier_day_replay_screen.dart';
import 'package:jarz_pos/src/features/fleet/presentation/screens/fleet_map_screen.dart';
import 'package:jarz_pos/src/features/geo/presentation/widgets/location_preview_map.dart';

import '../../helpers/fake_tile_provider.dart';
import 'fake_courier_tracking_repository.dart';

final _day = DateTime(2026, 12, 3);
final _labels = CourierTrackingLabels.forLanguage('en');

/// [sampleRouteJson] moved [dLat] degrees north.
Map<String, dynamic> _shifted(double dLat) {
  final json = sampleRouteJson(_day);
  Map<String, dynamic> move(Map<String, dynamic> m) => {
    ...m,
    if (m['lat'] is num) 'lat': (m['lat'] as num) + dLat,
  };
  for (final key in const ['points', 'stops', 'anomalies', 'orders']) {
    json[key] = [
      for (final entry in json[key] as List)
        move(entry as Map<String, dynamic>),
    ];
  }
  return json;
}

const _summary = [
  {'party_type': 'Employee', 'party': 'HR-EMP-5', 'party_name': 'Ahmed'},
  {'party_type': 'Employee', 'party': 'HR-EMP-6', 'party_name': 'Mona'},
];

List<Override> _overrides(FleetRepository repository) => [
  fleetRepositoryProvider.overrideWithValue(repository),
  canViewLiveCourierMapProvider.overrideWithValue(true),
  locationTileProviderProvider.overrideWithValue(FakeTileProvider()),
];

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _lifecycle(
  WidgetTester tester,
  List<AppLifecycleState> states,
) async {
  for (final state in states) {
    tester.binding.handleAppLifecycleStateChanged(state);
    await tester.pump();
  }
}

const _background = [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
];
const _foreground = [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
];

void main() {
  Future<void> pumpReplay(
    WidgetTester tester,
    FakeCourierTrackingRepository repository,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(repository),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: CourierDayReplayScreen(
            partyType: 'Employee',
            party: 'HR-EMP-5',
            courierName: 'Ahmed',
            date: _day,
          ),
        ),
      ),
    );
    await _settle(tester);
  }

  testWidgets('switching courier re-frames the map on the new route', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(
      routeJson: sampleRouteJson(_day),
      summaryJson: _summary,
    );
    await pumpReplay(tester, repository);

    MapCamera camera() =>
        MapCamera.of(tester.element(find.byType(PolylineLayer)));
    expect(camera().center.latitude, closeTo(30.05, 0.05));

    // The next courier worked two degrees further north.
    repository.routeJson = _shifted(2);
    await tester.tap(find.text('Ahmed'));
    await _settle(tester);
    await tester.tap(find.text('Mona'));
    await _settle(tester);

    expect(repository.routeCalls.last, 'Employee/HR-EMP-6/2026-12-03');
    expect(camera().center.latitude, closeTo(32.05, 0.05));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('backgrounding pauses playback and it stays paused', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(
      routeJson: sampleRouteJson(_day),
    );
    await pumpReplay(tester, repository);

    await tester.tap(find.byTooltip(_labels.play));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip(_labels.pause), findsOneWidget);

    await _lifecycle(tester, _background);
    expect(find.byTooltip(_labels.play), findsOneWidget);
    final frozen = find.textContaining(':').evaluate().length;

    await _lifecycle(tester, _foreground);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip(_labels.play), findsOneWidget);
    expect(find.textContaining(':').evaluate().length, frozen);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('opened by URL, back goes to the live map', (tester) async {
    final repository = FakeCourierTrackingRepository(
      routeJson: sampleRouteJson(_day),
    );
    final router = GoRouter(
      initialLocation: '/fleet/day',
      routes: [
        GoRoute(
          path: '/fleet',
          builder: (_, _) => const Scaffold(body: Text('live map')),
        ),
        GoRoute(
          path: '/fleet/day',
          builder: (_, _) => CourierDayReplayScreen(
            partyType: 'Employee',
            party: 'HR-EMP-5',
            date: _day,
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(repository),
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await _settle(tester);

    await tester.tap(find.byType(BackButtonIcon));
    await _settle(tester);
    expect(find.text('live map'), findsOneWidget);
  });

  testWidgets('resuming the app while the live map is covered does not poll', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(
      liveJson: const {'branches': []},
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: _overrides(repository),
        child: MaterialApp(
          navigatorObservers: [routeObserver],
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const FleetMapScreen(),
        ),
      ),
    );
    await _settle(tester);
    expect(repository.liveCalls, 1);

    Navigator.of(tester.element(find.byType(FleetMapScreen))).push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('replay on top')),
      ),
    );
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));

    await _lifecycle(tester, _background);
    await _lifecycle(tester, _foreground);
    await tester.pump(const Duration(seconds: 1));
    expect(repository.liveCalls, 1, reason: 'covered: resume must not poll');

    Navigator.of(tester.element(find.text('replay on top'))).pop();
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(repository.liveCalls, 2, reason: 'uncovered: poll again');

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
