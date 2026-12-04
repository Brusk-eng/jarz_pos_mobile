import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/fleet/data/fleet_repository.dart';
import 'package:jarz_pos/src/features/fleet/presentation/courier_tracking_labels.dart';
import 'package:jarz_pos/src/features/fleet/presentation/screens/courier_day_replay_screen.dart';
import 'package:jarz_pos/src/features/geo/presentation/widgets/location_preview_map.dart';

import '../../helpers/fake_tile_provider.dart';
import 'fake_courier_tracking_repository.dart';

final _day = DateTime(2026, 12, 3);

Future<void> _pump(
  WidgetTester tester, {
  required FleetRepository repository,
  bool canView = true,
  String? party = 'HR-EMP-5',
  DateTime? initialAt,
  Locale locale = const Locale('en'),
  Size size = const Size(1280, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fleetRepositoryProvider.overrideWithValue(repository),
        canViewLiveCourierMapProvider.overrideWithValue(canView),
        locationTileProviderProvider.overrideWithValue(FakeTileProvider()),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: CourierDayReplayScreen(
          partyType: party == null ? null : 'Employee',
          party: party,
          courierName: party == null ? null : 'Ahmed',
          date: _day,
          initialAt: initialAt,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

Future<void> _dispose(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

AppLocalizations _en() => lookupAppLocalizations(const Locale('en'));
final _labels = CourierTrackingLabels.forLanguage('en');

void main() {
  testWidgets('draws the day: totals, map and a time-ordered timeline', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(
      routeJson: sampleRouteJson(_day),
    );
    await _pump(tester, repository: repository);

    expect(repository.routeCalls, ['Employee/HR-EMP-5/2026-12-03']);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(PolylineLayer), findsOneWidget);
    expect(find.text(_labels.km(12345)), findsOneWidget);
    expect(find.text(_labels.duration(const Duration(minutes: 45))),
        findsOneWidget);
    // 2 out + arrived + delivered + failed + stop + alert + first + last.
    expect(find.text('${_labels.timeline} (9)'), findsOneWidget);
    expect(find.text(_en().courierAlertTypeSpeeding), findsOneWidget);
    // The clock starts at the first ping.
    expect(find.text('10:00:00 AM'), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('tapping a timeline row scrubs the clock there', (tester) async {
    final repository = FakeCourierTrackingRepository(
      routeJson: sampleRouteJson(_day),
    );
    await _pump(tester, repository: repository);

    await tester.tap(find.text(_en().courierAlertTypeSpeeding));
    await tester.pump();
    expect(find.text('10:45:00 AM'), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('play runs the clock to the last ping and stops', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(
      routeJson: sampleRouteJson(_day),
    );
    await _pump(tester, repository: repository);

    await tester.tap(find.byTooltip(_labels.play));
    await tester.pump(const Duration(milliseconds: 500));
    // ×300 for half a second = 150 s of the day.
    expect(find.text('10:02:30 AM'), findsOneWidget);
    await tester.pump(const Duration(seconds: 13));
    expect(find.text('11:00:00 AM'), findsOneWidget);
    // Stopped by itself: the play button is back.
    expect(find.byTooltip(_labels.play), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('opened for an alert, the clock starts at the alert time', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(
      routeJson: sampleRouteJson(_day),
    );
    await _pump(
      tester,
      repository: repository,
      initialAt: DateTime(2026, 12, 3, 10, 45),
    );
    expect(find.text('10:45:00 AM'), findsOneWidget);
    await _dispose(tester);
  });

  testWidgets('without a courier it offers the day\'s couriers', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(
      routeJson: sampleRouteJson(_day),
      summaryJson: [
        {
          'party_type': 'Employee',
          'party': 'HR-EMP-5',
          'party_name': 'Ahmed',
          'delivered': 3,
        },
      ],
    );
    await _pump(tester, repository: repository, party: null);

    expect(find.text(_labels.chooseCourierPrompt), findsOneWidget);
    expect(repository.routeCalls, isEmpty);

    await tester.tap(find.text('Ahmed'));
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(repository.routeCalls, ['Employee/HR-EMP-5/2026-12-03']);
    expect(find.byType(FlutterMap), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('a day with no tracking says so', (tester) async {
    final repository = FakeCourierTrackingRepository(routeJson: const {});
    await _pump(tester, repository: repository);
    expect(find.text(_labels.noTrackingTitle), findsOneWidget);
    expect(find.byType(FlutterMap), findsNothing);
    await _dispose(tester);
  });

  testWidgets('a failed load offers a retry', (tester) async {
    final repository = FakeCourierTrackingRepository(
      routeError: Exception('boom'),
    );
    await _pump(tester, repository: repository);
    expect(find.text(_labels.loadDayFailed), findsOneWidget);

    repository
      ..routeError = null
      ..routeJson = sampleRouteJson(_day);
    await tester.tap(find.text(_en().commonRetry));
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(find.byType(FlutterMap), findsOneWidget);
    await _dispose(tester);
  });

  testWidgets('a non-manager never reaches the endpoint', (tester) async {
    final repository = FakeCourierTrackingRepository();
    await _pump(tester, repository: repository, canView: false);
    expect(find.text(_en().fleetForbiddenTitle), findsOneWidget);
    expect(repository.routeCalls, isEmpty);
    await _dispose(tester);
  });

  testWidgets('phone layout stacks map, scrubber and timeline in Arabic', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(
      routeJson: sampleRouteJson(_day),
    );
    await _pump(
      tester,
      repository: repository,
      locale: const Locale('ar'),
      size: const Size(390, 844),
    );
    final ar = CourierTrackingLabels.forLanguage('ar');
    expect(find.text(ar.replayTitle), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.byType(FlutterMap))),
      TextDirection.rtl,
    );
    expect(tester.takeException(), isNull);
    await _dispose(tester);
  });
}
