import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/fleet/data/models/courier_tracking_models.dart';

/// Payloads captured from staging on 2026-12-04 (jarz_courier 908386c), so the
/// parsers are pinned to what the server really sends, not to the contract draft.
void main() {
  test('get_courier_day_summary row from staging parses', () {
    final row = CourierDaySummary.fromJson(<String, dynamic>{
      'party_type': 'Employee',
      'party': 'HR-EMP-000023',
      'branch': 'Dokki',
      'courier_name': 'Test',
      'orders': {'delivered': 3, 'failed': 1, 'out': 2},
      'distance_m': 987.2,
      'first_ping': '2026-12-04T21:32:09',
      'last_ping': '2026-12-04T21:43:09',
      'moving_minutes': 6.0,
      'stationary_minutes': 5.0,
      'anomalies': {'Excessive Idle': 2},
    });
    expect(row.name, 'Test');
    expect(row.party, 'HR-EMP-000023');
    expect(row.delivered, 3);
    expect(row.failed, 1);
    expect(row.out, 2);
    expect(row.distanceMeters, closeTo(987.2, 0.01));
    expect(row.first, isNotNull);
    expect(row.last, isNotNull);
    expect(row.movingSeconds, 360);
    expect(row.stoppedSeconds, 300);
    expect(row.alertTotal, 2);
  });

  test('get_route totals and stops from staging parse', () {
    final totals = RouteTotals.fromJson(<String, dynamic>{
      'distance_m': 987.2,
      'point_count': 12,
      'first': '2026-12-04T21:32:09',
      'last': '2026-12-04T21:43:09',
      'moving_seconds': 360,
      'stationary_seconds': 300,
      'gap_seconds': 0,
    });
    expect(totals.distanceMeters, closeTo(987.2, 0.01));
    expect(totals.movingSeconds, 360);
    expect(totals.stationarySeconds, 300);

    final stop = RouteStop.fromJson(<String, dynamic>{
      'start': '2026-12-04T21:38:09',
      'end': '2026-12-04T21:43:09',
      'minutes': 5.0,
      'lat': 30.0452,
      'lng': 31.217,
      'kind': 'other',
      'invoice': null,
      'ongoing': true,
    });
    expect(stop.kind, RouteStopKind.other);
    expect(stop.ongoing, isTrue);
    expect(stop.point, isNotNull);
    expect(stop.minutes, 5.0);
  });

  test('stop events use the server keys event/at', () {
    final event = RouteStopEvent.fromJson(<String, dynamic>{
      'invoice': 'ACC-SINV-1',
      'event': 'Arrived',
      'at': '2026-12-04T21:40:00',
      'latitude': 30.04,
      'longitude': 31.21,
      'source': 'app',
    });
    expect(event.type, 'Arrived');
    expect(event.start, isNotNull);
  });
}
