import 'package:dio/dio.dart';
import 'package:jarz_pos/src/features/notifications/data/notification_history_repository.dart';
import 'package:jarz_pos/src/features/notifications/data/notification_models.dart';

/// One row as the server sends it.
Map<String, dynamic> notificationRow(
  String name, {
  String sentAt = '2026-12-05 19:20:03',
  bool isRead = false,
  String type = 'task_notification',
  String title = 'Title',
  String body = 'Body',
  Map<String, dynamic>? data,
  String? referenceDoctype,
  String? referenceName,
  String? category,
  String? historyKey,
}) => {
  'name': name,
  'cursor': '$sentAt.000000|$name',
  'type': type,
  'title': title,
  'body': body,
  'sent_at': sentAt,
  'is_read': isRead,
  'reference_doctype': referenceDoctype,
  'reference_name': referenceName,
  'data': data ?? {'type': type, 'history_key': ?historyKey},
  'category': ?category,
  // Test-only: the key the fake marks by in mark_push_read.
  'history_key': ?historyKey,
};

/// The server's category order.
const _categoryOrder = [
  'orders',
  'stock',
  'approvals',
  'shift',
  'tasks',
  'chat',
  'other',
];

/// In-memory repository: pages are served from [rows] by cursor, newest
/// first, the way the server pages them.
class FakeNotificationRepository implements NotificationHistoryRepository {
  FakeNotificationRepository(
    List<Map<String, dynamic>> rows, {
    this.pageSize,
    this.sendCategories = true,
  }) : rows = [for (final r in rows) AppNotification.fromJson(r)],
       historyKeys = {
         for (final r in rows)
           if (r['history_key'] != null)
             r['name'] as String: r['history_key'] as String,
       };

  /// false: answer like a server older than the categories addendum.
  final bool sendCategories;

  /// name -> history_key, for mark_push_read.
  final Map<String, String> historyKeys;
  bool markPushReadMissing = false;
  final List<Map<String, Object?>> markPushReadCalls = [];

  final List<AppNotification> rows;

  /// When set, overrides the requested limit (to force several pages).
  final int? pageSize;

  bool unavailable = false;
  Object? failWith;
  Object? failMarkWith;
  final List<Map<String, Object?>> listCalls = [];
  final List<List<String>> markReadCalls = [];
  int markAllCalls = 0;
  int unreadCountCalls = 0;

  int get unread => rows.where((r) => !r.isRead).length;

  void _guard() {
    if (unavailable) {
      throw const NotificationHistoryUnavailable('HTTP 404');
    }
    final error = failWith;
    if (error != null) throw error;
  }

  @override
  Future<NotificationPage> getNotifications({
    int limit = 30,
    String? before,
    bool unreadOnly = false,
    String? category,
  }) async {
    listCalls.add({
      'limit': limit,
      'before': before,
      'unreadOnly': unreadOnly,
      'category': category,
    });
    _guard();
    var pool = [
      for (final r in rows)
        if ((!unreadOnly || !r.isRead) &&
            (category == null || r.category == category))
          r,
    ];
    if (before != null) {
      final index = pool.indexWhere((r) => r.cursor == before);
      pool = index < 0 ? const [] : pool.sublist(index + 1);
    }
    final size = pageSize ?? limit;
    final page = pool.take(size).toList();
    return NotificationPage(
      items: page,
      hasMore: pool.length > size,
      unreadCount: unread,
      categories: sendCategories ? _categories() : const [],
    );
  }

  /// Whole-history counts per category, in the server's order.
  List<NotificationCategoryCount> _categories() => [
    for (final key in _categoryOrder)
      if (rows.any((r) => r.category == key))
        NotificationCategoryCount(
          key: key,
          total: rows.where((r) => r.category == key).length,
          unread: rows.where((r) => r.category == key && !r.isRead).length,
        ),
  ];

  @override
  Future<MarkReadResult> markPushRead({
    String? historyKey,
    Map<String, dynamic>? data,
  }) async {
    markPushReadCalls.add({'history_key': historyKey, 'data': data});
    if (markPushReadMissing) {
      throw const NotificationHistoryUnavailable('HTTP 417');
    }
    _guard();
    var updated = 0;
    for (var i = 0; i < rows.length; i++) {
      if (historyKey != null &&
          historyKeys[rows[i].name] == historyKey &&
          !rows[i].isRead) {
        rows[i] = rows[i].copyWith(isRead: true);
        updated++;
      }
    }
    return MarkReadResult(updated: updated, unreadCount: unread);
  }

  @override
  Future<int> getUnreadCount() async {
    unreadCountCalls++;
    _guard();
    return unread;
  }

  @override
  Future<MarkReadResult> markRead(List<String> names) async {
    markReadCalls.add(names);
    _guard();
    final error = failMarkWith;
    if (error != null) throw error;
    var updated = 0;
    for (var i = 0; i < rows.length; i++) {
      if (names.contains(rows[i].name) && !rows[i].isRead) {
        rows[i] = rows[i].copyWith(isRead: true);
        updated++;
      }
    }
    return MarkReadResult(updated: updated, unreadCount: unread);
  }

  @override
  Future<MarkReadResult> markAllRead() async {
    markAllCalls++;
    _guard();
    final error = failMarkWith;
    if (error != null) throw error;
    final updated = unread;
    for (var i = 0; i < rows.length; i++) {
      rows[i] = rows[i].copyWith(isRead: true);
    }
    return MarkReadResult(updated: updated, unreadCount: 0);
  }
}

/// A Dio whose every request is answered by [handler] (no network).
Dio fakeDio(
  Object? Function(RequestOptions options) handler, {
  List<RequestOptions>? log,
}) {
  final dio = Dio(BaseOptions(baseUrl: 'https://erp.test'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, h) {
        log?.add(options);
        final answer = handler(options);
        if (answer is DioException) {
          h.reject(answer);
          return;
        }
        h.resolve(
          Response(requestOptions: options, data: answer, statusCode: 200),
        );
      },
    ),
  );
  return dio;
}

/// A Frappe-style error response.
DioException frappeError(
  RequestOptions options,
  int status,
  Map<String, dynamic> body,
) => DioException(
  requestOptions: options,
  type: DioExceptionType.badResponse,
  response: Response(requestOptions: options, statusCode: status, data: body),
);
