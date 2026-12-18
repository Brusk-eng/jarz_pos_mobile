import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/dio_provider.dart';
import 'models/courier_tracking_models.dart';
import 'models/fleet_models.dart';

final fleetRepositoryProvider = Provider<FleetRepository>((ref) {
  return FleetRepository(ref.watch(dioProvider));
});

/// The signed-in user is not a supervisor.
///
/// Kept as its own type because it is the one failure retrying can never fix:
/// `_ensure_ops_permission` deliberately excludes couriers, so a courier
/// hitting this screen must be told *why* instead of watching a spinner retry
/// forever.
class FleetPermissionDeniedException implements Exception {
  const FleetPermissionDeniedException();

  @override
  String toString() => 'FleetPermissionDeniedException';
}

/// The response arrived but was not the documented envelope.
class FleetMalformedResponseException implements Exception {
  const FleetMalformedResponseException(this.detail);

  final String detail;

  @override
  String toString() => 'FleetMalformedResponseException: $detail';
}

/// Reads live courier positions from `jarz_courier.api.tracking`.
///
/// The endpoint is Redis-only and explicitly safe to poll.
class FleetRepository {
  FleetRepository(this._dio);

  final Dio _dio;

  /// Fetches every courier position the caller is allowed to see.
  ///
  /// [branch] is the endpoint's own optional scope. Leaving it null does **not**
  /// mean "everything": the backend still scopes the answer to the caller, and
  /// an empty scope yields nothing rather than the whole fleet. Callers must
  /// never react to an empty result by retrying unscoped.
  Future<FleetSnapshot> getLivePositions({String? branch}) async {
    final Response<dynamic> response;
    try {
      response = await _dio.post(
        ApiEndpoints.getLiveCourierPositions,
        data: {
          if (branch != null && branch.trim().isNotEmpty) 'branch': branch.trim(),
        },
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 403) {
        throw const FleetPermissionDeniedException();
      }
      rethrow;
    }

    final payload = _unwrap(response.data);
    if (payload is! Map) {
      throw const FleetMalformedResponseException('expected a JSON object');
    }

    final map = Map<String, dynamic>.from(payload);
    if (map['success'] == false) {
      throw FleetMalformedResponseException(
        (map['error'] ?? map['message'] ?? 'request rejected').toString(),
      );
    }

    return FleetSnapshot.fromJson(map, fetchedAt: DateTime.now());
  }

  /// One courier's whole day from `get_route`: the path, stops, orders and
  /// alerts. Read from the DB, so safe to re-read every minute while a
  /// courier is selected.
  Future<CourierRoute> getCourierRoute({
    required String partyType,
    required String party,
    required DateTime date,
  }) async {
    final map = await _post(ApiEndpoints.getCourierRoute, {
      'party_type': partyType,
      'party': party,
      'date': fleetApiDate(date),
    });
    return CourierRoute.fromJson(map);
  }

  /// One row per courier for [date] from `get_courier_day_summary`.
  Future<List<CourierDaySummary>> getCourierDaySummary({
    required DateTime date,
    String? branch,
  }) async {
    final Response<dynamic> response;
    try {
      response = await _dio.post(
        ApiEndpoints.getCourierDaySummary,
        data: {
          'date': fleetApiDate(date),
          if (branch != null && branch.trim().isNotEmpty) 'branch': branch.trim(),
        },
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 403) {
        throw const FleetPermissionDeniedException();
      }
      rethrow;
    }
    final payload = _unwrap(response.data);
    if (payload is Map && payload['success'] == false) {
      throw FleetMalformedResponseException(
        (payload['error'] ?? payload['message'] ?? 'request rejected')
            .toString(),
      );
    }
    return parseCourierDaySummaries(payload);
  }

  /// Pins the courier's stops in [invoices] order (the full desired order).
  ///
  /// `invoices` goes out as a JSON-encoded list, as the endpoint expects.
  /// Errors (including a ValidationError refusal) propagate as the raw
  /// [DioException] so the UI can show the server's own sentence.
  Future<void> setCourierStopOrder({
    required String partyType,
    required String party,
    required List<String> invoices,
  }) async {
    await _dio.post(
      ApiEndpoints.setCourierStopOrder,
      data: {
        'party_type': partyType,
        'party': party,
        'invoices': jsonEncode(invoices),
      },
    );
  }

  /// Hands the courier's stop order back to the optimiser.
  Future<void> resetCourierStopOrder({
    required String partyType,
    required String party,
  }) async {
    await _dio.post(
      ApiEndpoints.resetCourierStopOrder,
      data: {'party_type': partyType, 'party': party},
    );
  }

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> data,
  ) async {
    final Response<dynamic> response;
    try {
      response = await _dio.post(endpoint, data: data);
    } on DioException catch (error) {
      if (error.response?.statusCode == 403) {
        throw const FleetPermissionDeniedException();
      }
      rethrow;
    }
    final payload = _unwrap(response.data);
    if (payload is! Map) {
      throw const FleetMalformedResponseException('expected a JSON object');
    }
    final map = Map<String, dynamic>.from(payload);
    if (map['success'] == false) {
      throw FleetMalformedResponseException(
        (map['error'] ?? map['message'] ?? 'request rejected').toString(),
      );
    }
    return map;
  }

  /// Unwraps Frappe's `{ "message": ... }` envelope.
  dynamic _unwrap(dynamic data) {
    if (data is Map && data.containsKey('message')) return data['message'];
    return data;
  }
}

/// `YYYY-MM-DD`, the date format every tracking endpoint takes.
String fleetApiDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
