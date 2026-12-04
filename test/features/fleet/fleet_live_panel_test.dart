import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/network/user_service.dart';
import 'package:jarz_pos/src/features/fleet/data/fleet_repository.dart';
import 'package:jarz_pos/src/features/fleet/data/models/courier_tracking_models.dart';
import 'package:jarz_pos/src/features/fleet/presentation/courier_tracking_labels.dart';
import 'package:jarz_pos/src/features/fleet/presentation/screens/fleet_map_screen.dart';
import 'package:jarz_pos/src/features/fleet/presentation/widgets/courier_live_panels.dart';
import 'package:jarz_pos/src/features/geo/presentation/widgets/location_preview_map.dart';

import '../../helpers/fake_tile_provider.dart';
import 'fake_courier_tracking_repository.dart';

final _labels = CourierTrackingLabels.forLanguage('en');
AppLocalizations _en() => lookupAppLocalizations(const Locale('en'));

/// A server with the phase-1 fields: one busy courier, one on duty offline.
Map<String, dynamic> _liveJson() {
  final now = DateTime.now();
  return {
    'ttl_seconds': 900,
    'branches': [
      {
        'branch': 'Nasr city',
        'as_of': stamp(now),
        'couriers': [
          {
            'party_type': 'Employee',
            'party': 'HR-EMP-5',
            'courier_name': 'Ahmed',
            'lat': 30.05,
            'lng': 31.24,
            'ts': stamp(now.subtract(const Duration(minutes: 1))),
            'status': 'stopped',
            'status_since': stamp(now.subtract(const Duration(minutes: 12))),
            'on_duty': true,
            'orders': [
              {
                'invoice': 'INV-1',
                'customer_name': 'Mona',
                'address': '12 Abbas St',
                'lat': 30.06,
                'lng': 31.25,
                'out_since': stamp(now.subtract(const Duration(minutes: 35))),
                'arrived_at': null,
              },
              {
                'invoice': 'INV-2',
                'customer_name': 'Hany',
                'address': '3 Makram Ebeid',
                'lat': null,
                'lng': null,
                'out_since': stamp(now.subtract(const Duration(minutes: 20))),
              },
            ],
            'today': {'delivered': 7, 'failed': 1, 'distance_m': 18250},
          },
          {
            'party_type': 'Employee',
            'party': 'HR-EMP-9',
            'courier_name': 'Omar',
            'lat': null,
            'lng': null,
            'status': 'offline',
            'on_duty': true,
            'last_ping_on': stamp(now.subtract(const Duration(minutes: 25))),
            'orders': [],
            'today': {'delivered': 2, 'failed': 0, 'distance_m': 4000},
          },
        ],
      },
    ],
  };
}

Future<void> _pump(
  WidgetTester tester, {
  required FleetRepository repository,
  Size size = const Size(1280, 900),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        fleetRepositoryProvider.overrideWithValue(repository),
        canViewLiveCourierMapProvider.overrideWithValue(true),
        locationTileProviderProvider.overrideWithValue(FakeTileProvider()),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const FleetMapScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

Future<void> _dispose(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

void main() {
  testWidgets('lists every courier on duty with status, orders and today', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(liveJson: _liveJson());
    await _pump(tester, repository: repository);

    expect(find.byType(CourierListPanel), findsOneWidget);
    expect(find.text('Ahmed'), findsOneWidget);
    // The offline courier is still listed, with how long they have been out.
    expect(find.text('Omar'), findsOneWidget);
    expect(
      find.text(_labels.status(
        CourierLiveStatus.offline,
        since: const Duration(minutes: 25),
      )),
      findsOneWidget,
    );
    expect(
      find.text(_labels.status(
        CourierLiveStatus.stopped,
        since: const Duration(minutes: 12),
      )),
      findsOneWidget,
    );
    expect(
      find.text(
        '${_labels.delivered(7)} · ${_labels.failed(1)} · '
        '${_labels.km(18250)}',
      ),
      findsOneWidget,
    );
    // Orders-in-hand badge.
    expect(find.text('2'), findsWidgets);
    // Busy first, offline last.
    expect(
      tester.getTopLeft(find.text('Ahmed')).dy,
      lessThan(tester.getTopLeft(find.text('Omar')).dy),
    );
    expect(find.text(_en().fleetUnlocatedBanner(1)), findsOneWidget);
    expect(repository.routeCalls, isEmpty);

    await _dispose(tester);
  });

  testWidgets('selecting a courier loads today\'s path and lists the orders', (
    tester,
  ) async {
    final today = DateTime.now();
    final repository = FakeCourierTrackingRepository(
      liveJson: _liveJson(),
      routeJson: sampleRouteJson(today),
    );
    await _pump(tester, repository: repository);

    await tester.tap(find.text('Ahmed'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(CourierDetailPanel), findsOneWidget);
    expect(repository.routeCalls, [
      'Employee/HR-EMP-5/${fleetApiDate(today)}',
    ]);
    expect(find.byType(PolylineLayer), findsOneWidget);
    expect(find.text('${_labels.ordersInHand} (2)'), findsOneWidget);
    expect(find.text('Mona'), findsOneWidget);
    expect(find.text('Hany'), findsOneWidget);
    expect(find.text(_labels.unpinned), findsOneWidget);
    expect(find.text(_labels.onTheWay), findsNWidgets(2));
    expect(find.text(_labels.replayDay), findsOneWidget);

    // Re-read every minute while selected.
    await tester.pump(const Duration(seconds: 61));
    await tester.pump();
    expect(repository.routeCalls, hasLength(2));

    // Closing returns to the list and stops the refresh.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(find.byType(CourierListPanel), findsOneWidget);
    await tester.pump(const Duration(seconds: 61));
    expect(repository.routeCalls, hasLength(2));

    await _dispose(tester);
  });

  testWidgets('an offline courier can be selected and shows a route error', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(
      liveJson: _liveJson(),
      routeError: Exception('boom'),
    );
    await _pump(tester, repository: repository);

    await tester.tap(find.text('Omar'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(CourierDetailPanel), findsOneWidget);
    expect(find.text(_labels.routeFailed), findsOneWidget);
    expect(find.text(_labels.noOrdersInHand), findsOneWidget);

    await _dispose(tester);
  });

  testWidgets('on a phone the list sits in a bottom sheet over the map', (
    tester,
  ) async {
    final repository = FakeCourierTrackingRepository(liveJson: _liveJson());
    await _pump(tester, repository: repository, size: const Size(390, 844));

    expect(find.byType(DraggableScrollableSheet), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.text('Ahmed'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _dispose(tester);
  });
}
