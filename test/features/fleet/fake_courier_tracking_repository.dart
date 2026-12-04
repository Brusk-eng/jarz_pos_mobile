import 'package:dio/dio.dart';
import 'package:jarz_pos/src/features/fleet/data/fleet_repository.dart';
import 'package:jarz_pos/src/features/fleet/data/models/courier_tracking_models.dart';
import 'package:jarz_pos/src/features/fleet/data/models/fleet_models.dart';

/// Canned answers for every tracking read; never touches the network.
class FakeCourierTrackingRepository extends FleetRepository {
  FakeCourierTrackingRepository({
    this.liveJson,
    this.routeJson = const {},
    this.summaryJson = const [],
    this.routeError,
    this.summaryError,
  }) : super(Dio());

  /// `get_live_positions` body (unwrapped). Null = no couriers.
  Map<String, dynamic>? liveJson;
  Map<String, dynamic> routeJson;
  dynamic summaryJson;
  Object? routeError;
  Object? summaryError;

  final List<String> routeCalls = [];
  int liveCalls = 0;
  final List<DateTime> summaryCalls = [];

  @override
  Future<FleetSnapshot> getLivePositions({String? branch}) async {
    liveCalls++;
    return FleetSnapshot.fromJson(
      liveJson ?? const {'branches': []},
      fetchedAt: DateTime.now(),
    );
  }

  @override
  Future<CourierRoute> getCourierRoute({
    required String partyType,
    required String party,
    required DateTime date,
  }) async {
    routeCalls.add('$partyType/$party/${fleetApiDate(date)}');
    final error = routeError;
    if (error != null) throw error;
    return CourierRoute.fromJson(routeJson);
  }

  @override
  Future<List<CourierDaySummary>> getCourierDaySummary({
    required DateTime date,
    String? branch,
  }) async {
    summaryCalls.add(date);
    final error = summaryError;
    if (error != null) throw error;
    return parseCourierDaySummaries(summaryJson);
  }
}

String two(int value) => value.toString().padLeft(2, '0');

/// Frappe's naive `YYYY-MM-DD HH:MM:SS`.
String stamp(DateTime value) =>
    '${value.year}-${two(value.month)}-${two(value.day)} '
    '${two(value.hour)}:${two(value.minute)}:${two(value.second)}';

/// A small, complete day on [day]: three fixes, a stop, two orders, an alert.
Map<String, dynamic> sampleRouteJson(DateTime day) {
  DateTime at(int h, int m) => DateTime(day.year, day.month, day.day, h, m);
  return {
    'party_type': 'Employee',
    'party': 'HR-EMP-5',
    'party_name': 'Ahmed',
    'points': [
      {'t': stamp(at(10, 0)), 'lat': 30.00, 'lng': 31.00},
      {'t': stamp(at(10, 30)), 'lat': 30.05, 'lng': 31.05},
      {'t': stamp(at(11, 0)), 'lat': 30.10, 'lng': 31.10},
    ],
    'totals': {
      'distance_m': 12345,
      'first': stamp(at(10, 0)),
      'last': stamp(at(11, 0)),
      'moving_seconds': 2700,
      'stationary_seconds': 900,
    },
    'stops': [
      {
        'start': stamp(at(10, 20)),
        'end': stamp(at(10, 35)),
        'minutes': 15,
        'lat': 30.05,
        'lng': 31.05,
        'kind': 'customer',
      },
    ],
    'events': [],
    'anomalies': [
      {
        'anomaly_type': 'Speeding',
        'severity': 'High',
        'detected_on': stamp(at(10, 45)),
        'lat': 30.07,
        'lng': 31.07,
      },
    ],
    'orders': [
      {
        'invoice': 'INV-1',
        'customer': 'Mona',
        'lat': 30.05,
        'lng': 31.05,
        'stages': {
          'out_for_delivery': stamp(at(10, 5)),
          'arrived': stamp(at(10, 20)),
          'delivered': stamp(at(10, 30)),
        },
      },
      {
        'invoice': 'INV-2',
        'customer': 'Hany',
        'stages': {
          'out_for_delivery': stamp(at(10, 5)),
          'failed': stamp(at(10, 55)),
        },
      },
    ],
  };
}
