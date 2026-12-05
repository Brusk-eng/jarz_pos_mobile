import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/network/frappe_error_message.dart';
import 'notification_models.dart';

final notificationHistoryRepositoryProvider =
    Provider<NotificationHistoryRepository>((ref) {
      return NotificationHistoryRepository(ref.watch(dioProvider));
    });

/// The server has no notification history (an older backend), or will not
/// serve it to this caller. The bell hides; nothing is shown as an error.
class NotificationHistoryUnavailable implements Exception {
  const NotificationHistoryUnavailable([this.reason = '']);

  final String reason;

  @override
  String toString() => 'NotificationHistoryUnavailable: $reason';
}

/// Reads and marks the user's own push history
/// (`jarz_pos.api.notification_history`).
class NotificationHistoryRepository {
  NotificationHistoryRepository(this._dio);

  /// Kept here rather than in `ApiEndpoints` so this feature ships as an OTA
  /// patch: `core/**` changes force a full APK.
  static const _base = '/api/method/jarz_pos.api.notification_history';
  static const getNotificationsEndpoint = '$_base.get_notifications';
  static const getUnreadCountEndpoint = '$_base.get_unread_count';
  static const markReadEndpoint = '$_base.mark_read';
  static const markAllReadEndpoint = '$_base.mark_all_read';
  static const markPushReadEndpoint = '$_base.mark_push_read';

  /// The server's ceiling for one page.
  static const maxPageSize = 100;

  final Dio _dio;

  /// Newest first. [before] is the `cursor` of the last row already shown;
  /// [category] (a key from the response's `categories`) narrows the list.
  Future<NotificationPage> getNotifications({
    int limit = 30,
    String? before,
    bool unreadOnly = false,
    String? category,
  }) async {
    final cursor = before?.trim() ?? '';
    final categoryKey = category?.trim() ?? '';
    final payload = await _call(
      () => _dio.get(
        getNotificationsEndpoint,
        queryParameters: {
          'limit': limit.clamp(1, maxPageSize),
          if (cursor.isNotEmpty) 'before': cursor,
          'unread_only': unreadOnly ? 1 : 0,
          if (categoryKey.isNotEmpty) 'category': categoryKey,
        },
      ),
      fallback: 'Failed to load notifications',
    );
    return NotificationPage.fromJson(payload);
  }

  Future<int> getUnreadCount() async {
    final payload = await _call(
      () => _dio.get(getUnreadCountEndpoint),
      fallback: 'Failed to load the unread count',
    );
    return MarkReadResult.fromJson(payload).unreadCount;
  }

  /// Marks [names] read (the server ignores rows that are not the caller's).
  Future<MarkReadResult> markRead(List<String> names) async {
    final payload = await _call(
      () => _dio.post(markReadEndpoint, data: {'names': jsonEncode(names)}),
      fallback: 'Failed to mark the notification read',
    );
    return MarkReadResult.fromJson(payload);
  }

  /// Marks read the row(s) of a push the user tapped in the tray, by the
  /// `history_key` the server put in its data. [data] (the whole tapped
  /// payload) lets the server recompute the key for a push sent before keys
  /// existed. An unknown key is not an error (`updated` 0).
  Future<MarkReadResult> markPushRead({
    String? historyKey,
    Map<String, dynamic>? data,
  }) async {
    final key = historyKey?.trim() ?? '';
    final payload = await _call(
      () => _dio.post(
        markPushReadEndpoint,
        data: {
          if (key.isNotEmpty) 'history_key': key,
          if (data != null && data.isNotEmpty) 'data': jsonEncode(data),
        },
      ),
      fallback: 'Failed to mark the notification read',
    );
    return MarkReadResult.fromJson(payload);
  }

  Future<MarkReadResult> markAllRead() async {
    final payload = await _call(
      () => _dio.post(markAllReadEndpoint),
      fallback: 'Failed to mark notifications read',
    );
    return MarkReadResult.fromJson(payload);
  }

  Future<Map<String, dynamic>> _call(
    Future<Response<dynamic>> Function() send, {
    required String fallback,
  }) async {
    try {
      final response = await send();
      return _unwrap(response.data);
    } on DioException catch (error) {
      if (isNotificationHistoryMissing(error)) {
        throw NotificationHistoryUnavailable(
          'HTTP ${error.response?.statusCode ?? '-'}',
        );
      }
      throw mapFrappeError(error, fallback: fallback);
    }
  }

  static Map<String, dynamic> _unwrap(dynamic data) {
    var body = data;
    if (body is String && body.trim().isNotEmpty) {
      try {
        body = jsonDecode(body);
      } catch (_) {
        return const {};
      }
    }
    if (body is Map && body.containsKey('message')) body = body['message'];
    if (body is Map) return Map<String, dynamic>.from(body);
    return const {};
  }
}

/// Whether a failed call means "this server has no notification history (or
/// will not serve it to this caller)", so the bell hides quietly, rather than
/// a real failure.
///
/// Decided only from:
/// * HTTP 403 / 404;
/// * Frappe's `exc_type` being `PermissionError`, `DoesNotExistError`,
///   `ModuleNotFoundError` or `ImportError`;
/// * the message saying the method is missing ("Failed to get method",
///   "No module named") or not whitelisted ("is not whitelisted").
///
/// Network failures and other server errors are NOT matched: those keep the
/// last known state and are retried on the next refresh.
bool isNotificationHistoryMissing(DioException error) {
  final status = error.response?.statusCode;
  if (status == 403 || status == 404) return true;
  if (error.response == null) return false;

  var data = error.response?.data;
  if (data is String) {
    try {
      data = jsonDecode(data);
    } catch (_) {
      // Not JSON; only the extracted message below applies.
    }
  }

  if (data is Map) {
    final excType = '${data['exc_type'] ?? ''}'.trim();
    const missingTypes = {
      'PermissionError',
      'DoesNotExistError',
      'ModuleNotFoundError',
      'ImportError',
    };
    if (missingTypes.contains(excType)) return true;
  }

  final messages = <String>[
    extractFrappeErrorMessage(error, fallback: ''),
    if (data is Map) ...[
      '${data['exception'] ?? ''}',
      '${data['_server_messages'] ?? ''}',
      '${data['message'] ?? ''}',
    ],
  ].map((m) => m.toLowerCase());
  const needles = [
    'failed to get method',
    'is not whitelisted',
    'no module named',
  ];
  return messages.any((m) => needles.any(m.contains));
}
