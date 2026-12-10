import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/timing_config.dart';
import '../../../core/network/dio_provider.dart'
    show SessionInterceptor;
import '../../../core/offline/offline_queue.dart';
import '../../../core/session/session_manager.dart';
import '../../../shared/app_update/app_identity_interceptor.dart';
import '../device/staff_device.dart';

/// Thrown for HTTP / Frappe errors. `{ok:false}` results are NOT thrown.
/// [code]: `NETWORK`, `UNAUTHENTICATED`, `HTTP_<status>` or Frappe `exc_type`.
class StaffApiException implements Exception {
  StaffApiException(this.code, this.message, {this.statusCode});
  final String code;
  final String message;
  final int? statusCode;

  bool get isNetwork => code == 'NETWORK';
  bool get isUnauthenticated => code == 'UNAUTHENTICATED';

  @override
  String toString() => 'StaffApiException($code): $message';
}

/// The one door every Staff screen calls through. [method] is the dotted path
/// (`jarz_pos.api.staff.get_my_tasks`). Returns the Frappe `message` map; a
/// message that is not a map comes back as `{'ok': true, 'data': <message>}`.
class StaffApi {
  StaffApi([Dio? dio, this.onDeadSession]) : _dio = dio;

  final Dio? _dio;

  /// Called when the server says the session is gone.
  final void Function()? onDeadSession;

  String? _csrf;

  Future<Map<String, dynamic>> get(
    String method, [
    Map<String, dynamic>? params,
  ]) => _send(method, params, true);

  Future<Map<String, dynamic>> post(
    String method, [
    Map<String, dynamic>? body,
  ]) => _send(method, body, false);

  Future<Map<String, dynamic>> _send(
    String method,
    Map<String, dynamic>? params,
    bool isGet,
  ) async {
    final dio = _dio;
    if (dio == null) {
      throw StaffApiException('NETWORK', 'No client configured.');
    }
    final wire = <String, dynamic>{
      for (final e in (params ?? const <String, dynamic>{}).entries)
        if (e.value != null)
          e.key: (e.value is Map || e.value is List)
              ? jsonEncode(e.value)
              : e.value,
    };
    Future<Response<dynamic>> once() => isGet
        ? dio.get('/api/method/$method', queryParameters: wire)
        : dio.post(
            '/api/method/$method',
            data: wire,
            options: _csrf == null
                ? null
                : Options(headers: {'X-Frappe-CSRF-Token': _csrf}),
          );
    try {
      Response<dynamic> r;
      try {
        r = await once();
      } on DioException catch (e) {
        final code = e.response?.statusCode;
        if (isGet && (code == 502 || code == 503 || code == 504)) {
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          r = await once();
        } else if (!isGet && _isCsrf(e) && await _refreshCsrf(dio)) {
          r = await once();
        } else {
          rethrow;
        }
      }
      return _unwrap(r.data);
    } on DioException catch (e) {
      final err = _toException(e);
      if (err.isUnauthenticated) onDeadSession?.call();
      throw err;
    }
  }

  Future<bool> _refreshCsrf(Dio dio) async {
    try {
      final r = await dio.get('/api/method/jarz_pos.api.staff.get_staff_bootstrap');
      final msg = r.data is Map ? (r.data as Map)['message'] : null;
      final t = msg is Map ? msg['csrf_token'] : null;
      if (t is String && t.isNotEmpty) {
        _csrf = t;
        return true;
      }
    } catch (_) {}
    return false;
  }
}

Map<String, dynamic> _unwrap(dynamic data) {
  var d = data;
  if (d is String && d.trim().startsWith('{')) {
    try {
      d = jsonDecode(d);
    } catch (_) {}
  }
  final msg = d is Map && d.containsKey('message') ? d['message'] : d;
  if (msg is Map) return Map<String, dynamic>.from(msg);
  return {'ok': true, 'data': msg};
}

bool _isCsrf(DioException e) {
  final r = e.response;
  if (r == null || r.statusCode != 400) return false;
  final b = r.data;
  return b is Map && '${b['exc_type']}' == 'CSRFTokenError';
}

StaffApiException _toException(DioException e) {
  final r = e.response;
  if (r == null) {
    return StaffApiException('NETWORK', e.message ?? 'No connection.');
  }
  var body = r.data;
  if (body is String && body.trim().startsWith('{')) {
    try {
      body = jsonDecode(body);
    } catch (_) {}
  }
  final status = r.statusCode;
  final text = body.toString().toLowerCase();
  final dead =
      status == 401 ||
      (status == 403 &&
          (text.contains('login to access') ||
              text.contains('sessionexpired') ||
              text.contains('not permitted to access this resource')));
  final excType = body is Map ? '${body['exc_type'] ?? ''}' : '';
  return StaffApiException(
    dead ? 'UNAUTHENTICATED' : (excType.isNotEmpty ? excType : 'HTTP_$status'),
    _serverMessage(body) ?? 'Request failed ($status).',
    statusCode: status,
  );
}

/// First readable message of a Frappe error body (`_server_messages` or `exception`).
String? _serverMessage(dynamic body) {
  if (body is! Map) return null;
  final sm = body['_server_messages'];
  if (sm is String && sm.isNotEmpty) {
    try {
      final list = jsonDecode(sm) as List;
      final out = <String>[];
      for (final item in list) {
        final m = item is String ? jsonDecode(item) : item;
        if (m is Map && m['message'] != null) {
          out.add('${m['message']}'.replaceAll(RegExp(r'<[^>]*>'), ''));
        }
      }
      if (out.isNotEmpty) return out.join('\n');
    } catch (_) {}
  }
  final ex = body['exception'];
  if (ex is String && ex.isNotEmpty) return ex.split(':').last.trim();
  return null;
}

/// Never parks a failed POST for replay (a replayed punch would double-record).
class StaffNoReplayQueue extends OfflineQueue {
  StaffNoReplayQueue() : super();
  @override
  Future<void> addTransaction(Map<String, dynamic> transaction) async {}
}

/// Dio of the Staff app: POS session handling (cookie / sid / site header)
/// without the POS build headers, plus `X-Jarz-Device` on every request.
final staffDioProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(
      baseUrl: dotenv.get('ERP_BASE_URL', fallback: ''),
      connectTimeout: NetworkTimeouts.httpConnect,
      receiveTimeout: NetworkTimeouts.httpReceive,
      sendTimeout: NetworkTimeouts.httpSend,
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
    ),
  );
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, h) async {
        o.headers['X-Jarz-Device'] = await StaffDevice.id();
        h.next(o);
      },
    ),
  );
  dio.interceptors.add(AppIdentityInterceptor('staff'));
  dio.interceptors.add(
    SessionInterceptor(
      SessionManager(),
      StaffNoReplayQueue(),
      dotenv.get('FRAPPE_SITE', fallback: ''),
      isWebOverride: kIsWeb,
      sendBuildIdentity: false,
    ),
  );
  return dio;
});

/// Set by the auth controller so a dead session sends the person to login.
final staffDeadSessionProvider = StateProvider<void Function()?>((ref) => null);

final staffApiProvider = Provider<StaffApi>((ref) {
  return StaffApi(
    ref.watch(staffDioProvider),
    () => ref.read(staffDeadSessionProvider)?.call(),
  );
});
