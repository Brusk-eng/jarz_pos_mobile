import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/fleet/data/models/courier_tracking_models.dart';
import 'package:jarz_pos/src/features/fleet/data/models/fleet_models.dart';
import 'package:jarz_pos/src/features/fleet/presentation/courier_tracking_routes.dart';
import 'package:latlong2/latlong.dart';

FleetSnapshot _snapshot(List<Map<String, dynamic>> couriers) =>
    FleetSnapshot.fromJson({
      'ttl_seconds': 900,
      'branches': [
        {
          'branch': 'Nasr city',
          'as_of': '2026-12-04 14:10:00',
          'couriers': couriers,
        },
      ],
    }, fetchedAt: DateTime(2026, 12, 4, 14, 10));

void main() {
  group('live positions, phase-1 fields', () {
    test('parses status, orders in hand and today totals', () {
      final snapshot = _snapshot([
        {
          'party_type': 'Employee',
          'party': 'HR-EMP-5',
          'courier_name': 'Ahmed',
          'lat': 30.05,
          'lng': 31.23,
          'ts': '2026-12-04 14:09:00',
          'status': 'at_customer',
          'status_since': '2026-12-04 14:02:11',
          'on_duty': true,
          'orders': [
            {
              'invoice': 'ACC-SINV-1',
              'customer_name': 'Mona',
              'address': '12 Abbas St',
              'lat': 30.06,
              'lng': 31.24,
              'out_since': '2026-12-04 13:40:00',
              'arrived_at': '2026-12-04 14:02:00',
              'leg_started_at': null,
            },
            {'invoice': 'ACC-SINV-2', 'lat': null, 'lng': null},
            {'customer_name': 'no invoice — dropped'},
          ],
          'today': {'delivered': 7, 'failed': 1, 'distance_m': 18250},
        },
      ]);

      final courier = snapshot.couriers.single;
      expect(courier.partyType, 'Employee');
      expect(courier.party, 'HR-EMP-5');
      expect(courier.canLoadRoute, isTrue);
      expect(courier.status, CourierLiveStatus.atCustomer);
      expect(courier.statusSince, DateTime(2026, 12, 4, 14, 2, 11));
      expect(courier.onDuty, isTrue);
      expect(courier.orders, hasLength(2));
      expect(courier.orders.first.customerName, 'Mona');
      expect(courier.orders.first.point, const LatLng(30.06, 31.24));
      expect(courier.orders.first.hasArrived, isTrue);
      expect(courier.orders.last.point, isNull);
      expect(courier.today!.delivered, 7);
      expect(courier.today!.failed, 1);
      expect(courier.today!.distanceMeters, 18250);
    });

    test('an on-duty courier with no position is listed as offline', () {
      final snapshot = _snapshot([
        {
          'party_type': 'Employee',
          'party': 'HR-EMP-9',
          'courier_name': 'Omar',
          'lat': null,
          'lng': null,
          'status': 'offline',
          'on_duty': true,
          'last_ping_on': '2026-12-04 13:50:00',
          'orders': [],
        },
      ]);
      final courier = snapshot.couriers.single;
      expect(courier.hasFix, isFalse);
      expect(snapshot.unlocated, [courier]);
      expect(courier.effectiveStatus, CourierLiveStatus.offline);
      // The run's last ping ages the courier instead of "unknown".
      expect(courier.timestamp, DateTime(2026, 12, 4, 13, 50));
    });

    test('an older server degrades cleanly', () {
      final snapshot = _snapshot([
        {'courier': 'C1', 'courier_name': 'Ahmed', 'lat': 30.0, 'lng': 31.0},
        {'courier': 'C2', 'courier_name': 'Mona'},
      ]);
      final located = snapshot.couriers.first;
      final unlocated = snapshot.couriers.last;
      expect(located.status, isNull);
      expect(located.effectiveStatus, isNull);
      expect(located.canLoadRoute, isFalse);
      expect(located.orders, isEmpty);
      expect(located.today, isNull);
      expect(unlocated.effectiveStatus, CourierLiveStatus.offline);
    });

    test('status spellings', () {
      expect(parseCourierLiveStatus('moving'), CourierLiveStatus.moving);
      expect(parseCourierLiveStatus('Stopped'), CourierLiveStatus.stopped);
      expect(parseCourierLiveStatus('at branch'), CourierLiveStatus.atBranch);
      expect(parseCourierLiveStatus('at-customer'), CourierLiveStatus.atCustomer);
      expect(parseCourierLiveStatus('teleporting'), isNull);
      expect(parseCourierLiveStatus(null), isNull);
    });
  });

  group('get_route', () {
    final route = CourierRoute.fromJson({
      'party_type': 'Employee',
      'party': 'HR-EMP-5',
      'party_name': 'Ahmed',
      'points': [
        // Deliberately out of order: the client sorts by time.
        {'t': '2026-12-04 10:10:00', 'lat': 30.2, 'lng': 31.2, 'acc': 8},
        {'t': '2026-12-04 10:00:00', 'lat': 30.0, 'lng': 31.0, 'mocked': 0},
        {'t': '2026-12-04 10:20:00', 'lat': 30.2, 'lng': 31.4, 'mocked': 1},
        {'t': '2026-12-04 10:30:00', 'lat': 0, 'lng': 0}, // no-fix sentinel
      ],
      'totals': {
        'distance_m': 4200,
        'first': '2026-12-04 10:00:00',
        'last': '2026-12-04 10:20:00',
        'moving_seconds': 900,
        'stationary_seconds': 300,
        'gap_seconds': 0,
      },
      'stops': [
        {
          'start': '2026-12-04 10:05:00',
          'end': '2026-12-04 10:08:00',
          'minutes': 3,
          'lat': 30.1,
          'lng': 31.1,
          'kind': 'customer',
          'ongoing': false,
        },
        {
          'start': '2026-12-04 09:55:00',
          'lat': 30.0,
          'lng': 31.0,
          'kind': 'branch',
          'ongoing': true,
        },
      ],
      'events': [
        {'event_type': 'arrived_customer', 'started_at': '2026-12-04 10:05:30'},
      ],
      'anomalies': [
        {
          'name': 'CA-1',
          'anomaly_type': 'Speeding',
          'severity': 'High',
          'detected_on': '2026-12-04 10:12:00',
          'lat': 30.2,
          'lng': 31.3,
        },
      ],
      'orders': [
        {
          'invoice': 'INV-2',
          'customer': 'Mona',
          'lat': 30.1,
          'lng': 31.1,
          'stages': {
            'out_for_delivery': '2026-12-04 10:01:00',
            'arrived': '2026-12-04 10:05:00',
            'delivered': '2026-12-04 10:07:00',
          },
        },
        {
          'invoice': 'INV-1',
          'customer_name': 'Hany',
          'stages': [
            {'stage': 'Out for Delivery', 'at': '2026-12-04 10:00:30'},
            {'stage': 'Failed', 'at': '2026-12-04 10:18:00'},
          ],
        },
        {
          'invoice': 'INV-3',
          'out_since': '2026-12-04 10:15:00',
          'delivery_date': '2026-12-04',
          'arrived_at': '2026-12-04 10:19:00',
        },
      ],
    });

    test('points are sorted by time and sentinels dropped', () {
      expect(route.points, hasLength(3));
      expect(route.points.first.point, const LatLng(30.0, 31.0));
      expect(route.points.last.mocked, isTrue);
      expect(route.points[1].accuracyMeters, 8);
      expect(route.firstTime, DateTime(2026, 12, 4, 10));
      expect(route.lastTime, DateTime(2026, 12, 4, 10, 20));
      expect(route.courierName, 'Ahmed');
    });

    test('totals, stops, events and anomalies', () {
      expect(route.totals.distanceMeters, 4200);
      expect(route.totals.movingSeconds, 900);
      expect(route.totals.stationarySeconds, 300);
      expect(route.stops.first.kind, RouteStopKind.customer);
      expect(route.stops.first.durationMinutes, 3);
      expect(route.stops.last.kind, RouteStopKind.branch);
      expect(route.stops.last.ongoing, isTrue);
      expect(route.events.single.type, 'arrived_customer');
      expect(route.anomalies.single.type, 'Speeding');
      expect(route.anomalies.single.point, const LatLng(30.2, 31.3));
    });

    test('order stages from a map, a list and flat keys', () {
      final byInvoice = {for (final o in route.orders) o.invoice: o};
      final mapped = byInvoice['INV-2']!;
      expect(mapped.outAt, DateTime(2026, 12, 4, 10, 1));
      expect(mapped.arrivedAt, DateTime(2026, 12, 4, 10, 5));
      expect(mapped.deliveredAt, DateTime(2026, 12, 4, 10, 7));
      expect(mapped.isDelivered, isTrue);

      final listed = byInvoice['INV-1']!;
      expect(listed.customer, 'Hany');
      expect(listed.outAt, DateTime(2026, 12, 4, 10, 0, 30));
      expect(listed.isFailed, isTrue);

      final flat = byInvoice['INV-3']!;
      expect(flat.outAt, DateTime(2026, 12, 4, 10, 15));
      expect(flat.arrivedAt, DateTime(2026, 12, 4, 10, 19));
      // `delivery_date` is the promise, not a delivery.
      expect(flat.isDelivered, isFalse);
    });

    test('positionAt interpolates between fixes and clamps at the ends', () {
      final mid = route.positionAt(DateTime(2026, 12, 4, 10, 5))!;
      expect(mid.latitude, closeTo(30.1, 1e-9));
      expect(mid.longitude, closeTo(31.1, 1e-9));
      expect(
        route.positionAt(DateTime(2026, 12, 4, 9)),
        const LatLng(30.0, 31.0),
      );
      expect(
        route.positionAt(DateTime(2026, 12, 4, 23)),
        const LatLng(30.2, 31.4),
      );
    });

    test('the timeline mixes everything in time order', () {
      final timeline = buildCourierTimeline(route);
      final times = timeline.map((e) => e.time).toList();
      final sorted = [...times]..sort();
      expect(times, sorted);
      expect(timeline.first.kind, CourierTimelineKind.stop); // 09:55 branch
      expect(
        timeline.where((e) => e.kind == CourierTimelineKind.firstPing),
        hasLength(1),
      );
      expect(timeline.last.kind, CourierTimelineKind.lastPing);
      expect(
        timeline.where((e) => e.kind == CourierTimelineKind.orderStage),
        hasLength(7),
      );
      expect(
        timeline.where((e) => e.kind == CourierTimelineKind.alert),
        hasLength(1),
      );
      // "Out" happens at the branch: it must not jump the map to the customer.
      final out = timeline.firstWhere(
        (e) => e.stage == OrderStage.out && e.order!.invoice == 'INV-2',
      );
      expect(out.point, isNull);
    });

    test('an empty payload is an empty day, not an error', () {
      final empty = CourierRoute.fromJson(const {});
      expect(empty.isEmpty, isTrue);
      expect(empty.firstTime, isNull);
      expect(empty.positionAt(DateTime(2026)), isNull);
      expect(buildCourierTimeline(empty), isEmpty);
    });
  });

  test('stage classification', () {
    expect(classifyOrderStage('out_for_delivery'), OrderStage.out);
    expect(classifyOrderStage('Out For Delivery'), OrderStage.out);
    expect(classifyOrderStage('arrived_at'), OrderStage.arrived);
    expect(classifyOrderStage('Delivered'), OrderStage.delivered);
    expect(classifyOrderStage('undelivered'), OrderStage.failed);
    expect(classifyOrderStage('failed_at'), OrderStage.failed);
    expect(classifyOrderStage('delivery_date'), isNull);
    expect(classifyOrderStage('leg_started_at'), isNull);
    expect(classifyOrderStage('posting_time'), isNull);
  });

  test('thinPath keeps the ends and caps the count', () {
    final path = [for (var i = 0; i < 10000; i++) LatLng(30 + i * 1e-5, 31)];
    final thin = thinPath(path, maxPoints: 3000);
    expect(thin, hasLength(3000));
    expect(thin.first, path.first);
    expect(thin.last, path.last);
    final short = path.take(10).toList();
    expect(identical(thinPath(short), short), isTrue);
  });

  group('get_courier_day_summary', () {
    test('flat rows, nested totals, alert maps and lists', () {
      final rows = parseCourierDaySummaries({
        'date': '2026-12-04',
        'couriers': [
          {
            'party_type': 'Employee',
            'party': 'HR-EMP-1',
            'party_name': 'Ahmed',
            'branch': 'Nasr city',
            'delivered': 5,
            'failed': 1,
            'out': 2,
            'distance_m': 12000,
            'first': '2026-12-04 09:00:00',
            'last': '2026-12-04 17:30:00',
            'moving_seconds': 7200,
            'stationary_seconds': 3600,
            'alerts': {'Speeding': 2, 'Excessive Idle': 1},
          },
          {
            'party_type': 'Employee',
            'party': 'HR-EMP-2',
            'courier_name': 'Mona',
            'totals': {
              'distance_km': 3.5,
              'moving_minutes': 30,
              'stopped_minutes': 15,
            },
            'orders': {'delivered': 9, 'failed': 0, 'out_for_delivery': 1},
            'anomalies': [
              {'anomaly_type': 'Speeding'},
              {'anomaly_type': 'Speeding'},
              {'type': 'Mock GPS', 'count': 3},
            ],
          },
          {'party_type': 'Employee', 'party': ''}, // nothing to show
        ],
      });
      expect(rows, hasLength(2));
      final ahmed = rows.first;
      expect(ahmed.displayName, 'Ahmed');
      expect(ahmed.delivered, 5);
      expect(ahmed.out, 2);
      expect(ahmed.distanceMeters, 12000);
      expect(ahmed.movingSeconds, 7200);
      expect(ahmed.stoppedSeconds, 3600);
      expect(ahmed.first, DateTime(2026, 12, 4, 9));
      expect(ahmed.alertsByType, {'Speeding': 2, 'Excessive Idle': 1});
      expect(ahmed.alertTotal, 3);
      expect(ahmed.canReplay, isTrue);

      final mona = rows.last;
      expect(mona.displayName, 'Mona');
      expect(mona.delivered, 9);
      expect(mona.out, 1);
      expect(mona.distanceMeters, 3500);
      expect(mona.movingSeconds, 1800);
      expect(mona.stoppedSeconds, 900);
      expect(mona.alertsByType, {'Speeding': 2, 'Mock GPS': 3});
      expect(mona.alertTotal, 5);

      final sorted = sortDaySummaries(rows);
      expect(sorted.map((r) => r.displayName), ['Mona', 'Ahmed']);
    });

    test('a bare list and an orders list are both understood', () {
      final rows = parseCourierDaySummaries([
        {
          'party_type': 'Employee',
          'party': 'HR-EMP-3',
          'orders': [
            {'invoice': 'A', 'stages': {'delivered': '2026-12-04 10:00:00'}},
            {'invoice': 'B', 'state': 'Failed'},
            {'invoice': 'C', 'stages': {'out': '2026-12-04 11:00:00'}},
          ],
        },
      ]);
      expect(rows.single.delivered, 1);
      expect(rows.single.failed, 1);
      expect(rows.single.out, 1);
      // No name at all: the party id stands in.
      expect(rows.single.displayName, 'HR-EMP-3');
    });

    test('anything else is an empty report', () {
      expect(parseCourierDaySummaries(null), isEmpty);
      expect(parseCourierDaySummaries('nope'), isEmpty);
      expect(parseCourierDaySummaries({'couriers': 'nope'}), isEmpty);
    });
  });

  group('replay route parameters', () {
    test('location round-trips', () {
      final location = courierDayReplayLocation(
        partyType: 'Employee',
        party: 'HR-EMP-5',
        date: DateTime(2026, 12, 4),
        name: 'أحمد',
        at: DateTime(2026, 12, 4, 14, 5, 9),
      );
      final uri = Uri.parse(location);
      expect(uri.path, '/fleet/day');
      expect(uri.queryParameters['party'], 'HR-EMP-5');
      expect(uri.queryParameters['name'], 'أحمد');
      final date = parseCourierDayDate(uri.queryParameters['date']);
      expect(date, DateTime(2026, 12, 4));
      expect(
        parseCourierDayAt(uri.queryParameters['at'], date),
        DateTime(2026, 12, 4, 14, 5, 9),
      );
    });

    test('a bare clock time lands on the given day; junk is ignored', () {
      final date = DateTime(2026, 12, 4);
      expect(parseCourierDayAt('14:05', date), DateTime(2026, 12, 4, 14, 5));
      expect(parseCourierDayAt('soon', date), isNull);
      expect(parseCourierDayAt(null, date), isNull);
      final today = DateTime.now();
      expect(
        parseCourierDayDate('garbage'),
        DateTime(today.year, today.month, today.day),
      );
    });
  });
}
