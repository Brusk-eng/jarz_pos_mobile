import 'dart:convert';

import 'package:dio/dio.dart';

import 'order_call_models.dart';

/// Endpoint paths live here: this feature does not touch the shared
/// `ApiEndpoints` file.
class OrderCallEndpoints {
  static const logOrderCalls = '/api/method/jarz_pos.api.order_calls.log_order_calls';
  static const getOrderCalls = '/api/method/jarz_pos.api.order_calls.get_order_calls';
  static const getCallCompliance =
      '/api/method/jarz_pos.api.order_calls.get_call_compliance';
  static const reportCallDevice =
      '/api/method/jarz_pos.api.order_calls.report_call_device';
  static const getCallDevices =
      '/api/method/jarz_pos.api.order_calls.get_call_devices';
  static const getDeviceCalls = '/api/method/jarz_pos.api.order_calls.get_device_calls';
}

/// Max rows the backend takes in one `log_order_calls` request.
const int kMaxCallsPerRequest = 200;

abstract class OrderCallRepository {
  Future<LogCallsResult> logCalls(List<Map<String, dynamic>> calls);
  Future<List<OrderCallEntry>> getOrderCalls(String invoice);
  Future<CallCompliance> getCompliance({
    required String fromDate,
    required String toDate,
    String? posProfile,
  });
  Future<void> reportCallDevice(Map<String, dynamic> report);
  Future<CallDevices?> getCallDevices();
  Future<DeviceCalls> getDeviceCalls({
    required String fromDate,
    required String toDate,
    String? posProfile,
    bool onlyUnmatched = false,
  });
}

class DioOrderCallRepository implements OrderCallRepository {
  DioOrderCallRepository(this._dio);
  final Dio _dio;

  dynamic _message(Response<dynamic> r) {
    final d = r.data;
    return d is Map ? (d['message'] ?? d) : d;
  }

  @override
  Future<LogCallsResult> logCalls(List<Map<String, dynamic>> calls) async {
    final r = await _dio.post(
      OrderCallEndpoints.logOrderCalls,
      data: {'calls': jsonEncode(calls)},
    );
    final m = _message(r);
    return LogCallsResult.fromJson(m is Map ? Map<String, dynamic>.from(m) : const {});
  }

  @override
  Future<List<OrderCallEntry>> getOrderCalls(String invoice) async {
    final r = await _dio.post(
      OrderCallEndpoints.getOrderCalls,
      data: {'invoice': invoice},
    );
    final m = _message(r);
    return [
      for (final e in (m is List ? m : const []))
        if (e is Map) OrderCallEntry.fromJson(Map<String, dynamic>.from(e)),
    ];
  }

  @override
  Future<CallCompliance> getCompliance({
    required String fromDate,
    required String toDate,
    String? posProfile,
  }) async {
    final r = await _dio.post(
      OrderCallEndpoints.getCallCompliance,
      data: {
        'from_date': fromDate,
        'to_date': toDate,
        if (posProfile != null && posProfile.isNotEmpty) 'pos_profile': posProfile,
      },
    );
    final m = _message(r);
    return CallCompliance.fromJson(m is Map ? Map<String, dynamic>.from(m) : const {});
  }

  @override
  Future<DeviceCalls> getDeviceCalls({
    required String fromDate,
    required String toDate,
    String? posProfile,
    bool onlyUnmatched = false,
  }) async {
    final r = await _dio.post(
      OrderCallEndpoints.getDeviceCalls,
      data: {
        'from_date': fromDate,
        'to_date': toDate,
        if (posProfile != null && posProfile.isNotEmpty) 'pos_profile': posProfile,
        'only_unmatched': onlyUnmatched ? 1 : 0,
      },
    );
    final m = _message(r);
    return DeviceCalls.fromJson(m is Map ? Map<String, dynamic>.from(m) : const {});
  }

  @override
  Future<void> reportCallDevice(Map<String, dynamic> report) async {
    await _dio.post(OrderCallEndpoints.reportCallDevice, data: report);
  }

  /// Null when the backend does not have the endpoint yet (old server).
  @override
  Future<CallDevices?> getCallDevices() async {
    try {
      final r = await _dio.post(OrderCallEndpoints.getCallDevices, data: {});
      final m = _message(r);
      if (m is! Map) return null;
      return CallDevices.fromJson(Map<String, dynamic>.from(m));
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 404 || code == 403 || code == 417 || code == 500) return null;
      rethrow;
    }
  }
}
