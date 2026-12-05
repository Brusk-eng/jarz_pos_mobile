import 'dart:convert';

/// One row of `jarz_pos.api.notification_history.get_notifications`: a push
/// that was sent to this user (whether or not the phone showed it).
class AppNotification {
  const AppNotification({
    required this.name,
    required this.cursor,
    required this.type,
    required this.title,
    required this.body,
    required this.sentAtRaw,
    required this.sentAt,
    required this.isRead,
    this.referenceDoctype,
    this.referenceName,
    this.data = const {},
    this.category = '',
  });

  /// Document name; what `mark_read` takes.
  final String name;

  /// Opaque paging key (`"<sent_at>|<name>"`); the last row's cursor is the
  /// next page's `before`.
  final String cursor;

  /// The push's `data["type"]`, e.g. `task_notification`.
  final String type;
  final String title;

  /// Full body; may hold several lines (`\n`).
  final String body;

  /// `sent_at` exactly as the server sent it (server wall-clock time).
  final String sentAtRaw;

  /// [sentAtRaw] parsed as a local wall-clock time, or null when unparseable.
  final DateTime? sentAt;
  final bool isRead;
  final String? referenceDoctype;
  final String? referenceName;

  /// The push's data payload as sent.
  final Map<String, dynamic> data;

  /// Server-side category key (`orders`, `stock`, ...); empty from a server
  /// older than the categories addendum.
  final String category;

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final sentAtRaw = _str(json['sent_at']);
    final name = _str(json['name']);
    final cursor = _str(json['cursor']);
    return AppNotification(
      name: name,
      cursor: cursor.isNotEmpty ? cursor : '$sentAtRaw|$name',
      type: _str(json['type']),
      title: _str(json['title']),
      body: _str(json['body']),
      sentAtRaw: sentAtRaw,
      sentAt: parseServerDateTime(sentAtRaw),
      isRead: _bool(json['is_read']),
      referenceDoctype: _nullable(json['reference_doctype']),
      referenceName: _nullable(json['reference_name']),
      data: _map(json['data']),
      category: _str(json['category']),
    );
  }

  AppNotification copyWith({bool? isRead}) => AppNotification(
    name: name,
    cursor: cursor,
    type: type,
    title: title,
    body: body,
    sentAtRaw: sentAtRaw,
    sentAt: sentAt,
    isRead: isRead ?? this.isRead,
    referenceDoctype: referenceDoctype,
    referenceName: referenceName,
    data: data,
    category: category,
  );

  /// The payload the push-tap table reads: the data as sent, with the row's
  /// own type (and reference) filled in when the payload lacks them.
  Map<String, dynamic> get routingData {
    final out = <String, dynamic>{...data};
    if (_str(out['type']).isEmpty && type.isNotEmpty) out['type'] = type;
    if (referenceDoctype == 'Sales Invoice' &&
        (referenceName ?? '').isNotEmpty &&
        _str(out['invoice_id']).isEmpty) {
      out['invoice_id'] = referenceName;
    }
    return out;
  }

  /// Whether this push is about one order (a Sales Invoice).
  bool get isAboutOrder =>
      referenceDoctype == 'Sales Invoice' ||
      _str(data['invoice_id']).isNotEmpty ||
      _str(data['invoice_name']).isNotEmpty;
}

/// One entry of the response's `categories`: a category the user has rows
/// in, with counts over the whole history (not the current filter).
class NotificationCategoryCount {
  const NotificationCategoryCount({
    required this.key,
    required this.total,
    required this.unread,
  });

  final String key;
  final int total;
  final int unread;

  NotificationCategoryCount copyWith({int? unread}) =>
      NotificationCategoryCount(
        key: key,
        total: total,
        unread: unread ?? this.unread,
      );

  /// Null for an entry without a key.
  static NotificationCategoryCount? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final key = _str(raw['key']);
    if (key.isEmpty) return null;
    return NotificationCategoryCount(
      key: key,
      total: _int(raw['total']),
      unread: _int(raw['unread']),
    );
  }
}

/// One page of history plus the user's unread total.
class NotificationPage {
  const NotificationPage({
    required this.items,
    required this.hasMore,
    required this.unreadCount,
    this.categories = const [],
  });

  final List<AppNotification> items;
  final bool hasMore;
  final int unreadCount;

  /// Categories the user has rows in, in the server's order. Empty from a
  /// server older than the categories addendum (then: no chips).
  final List<NotificationCategoryCount> categories;

  factory NotificationPage.fromJson(Map<String, dynamic> json) {
    final raw = json['items'];
    final items = <AppNotification>[
      if (raw is List)
        for (final row in raw)
          if (row is Map)
            AppNotification.fromJson(Map<String, dynamic>.from(row)),
    ];
    final rawCategories = json['categories'];
    return NotificationPage(
      items: items,
      hasMore: _bool(json['has_more']),
      unreadCount: _int(json['unread_count']),
      categories: [
        if (rawCategories is List)
          for (final raw in rawCategories)
            ?NotificationCategoryCount.tryParse(raw),
      ],
    );
  }
}

/// `mark_read` / `mark_all_read` answer.
class MarkReadResult {
  const MarkReadResult({required this.updated, required this.unreadCount});

  final int updated;
  final int unreadCount;

  factory MarkReadResult.fromJson(Map<String, dynamic> json) => MarkReadResult(
    updated: _int(json['updated']),
    unreadCount: _int(json['unread_count']),
  );
}

/// Parses a Frappe datetime (`2026-12-05 19:20:03[.123456]`) as local
/// wall-clock time. Null for an empty or unreadable value.
DateTime? parseServerDateTime(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return null;
  return DateTime.tryParse(value.replaceFirst(' ', 'T'));
}

String _str(Object? value) => value == null ? '' : value.toString().trim();

String? _nullable(Object? value) {
  final s = _str(value);
  return s.isEmpty ? null : s;
}

bool _bool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final s = _str(value).toLowerCase();
  return s == '1' || s == 'true' || s == 'yes';
}

int _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(_str(value)) ?? 0;
}

/// The stored payload is a map, or (from an older row) a JSON string of one.
Map<String, dynamic> _map(Object? value) {
  if (value is Map) return Map<String, dynamic>.from(value);
  if (value is String && value.trim().isNotEmpty) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {
      // Not JSON: no payload to route on.
    }
  }
  return const {};
}
