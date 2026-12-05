import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/constants/app_routes.dart';
import 'package:jarz_pos/src/features/notifications/data/notification_history_repository.dart';
import 'package:jarz_pos/src/features/notifications/data/notification_models.dart';
import 'package:jarz_pos/src/features/notifications/presentation/notifications_screen.dart';

import 'notification_fakes.dart';

void main() {
  group('AppNotification.fromJson', () {
    test('reads every contract field', () {
      final n = AppNotification.fromJson({
        'name': 'a1b2c3',
        'cursor': '2026-12-05 19:20:03.123456|a1b2c3',
        'type': 'ofd_negative_stock',
        'title': 'Stock went negative',
        'body': 'Line one\nLine two',
        'sent_at': '2026-12-05 19:20:03',
        'is_read': false,
        'reference_doctype': 'Sales Invoice',
        'reference_name': 'ACC-SINV-2026-00001',
        'data': {
          'type': 'ofd_negative_stock',
          'invoice_id': 'ACC-SINV-2026-00001',
        },
      });
      expect(n.name, 'a1b2c3');
      expect(n.cursor, '2026-12-05 19:20:03.123456|a1b2c3');
      expect(n.type, 'ofd_negative_stock');
      expect(n.body, 'Line one\nLine two');
      expect(n.sentAt, DateTime(2026, 12, 5, 19, 20, 3));
      expect(n.isRead, isFalse);
      expect(n.referenceDoctype, 'Sales Invoice');
      expect(n.referenceName, 'ACC-SINV-2026-00001');
      expect(n.data['invoice_id'], 'ACC-SINV-2026-00001');
      expect(n.isAboutOrder, isTrue);
    });

    test('tolerates Frappe 0/1 flags, a JSON-string payload and nulls', () {
      final n = AppNotification.fromJson({
        'name': 'x',
        'sent_at': '2026-12-01 08:00:00',
        'is_read': 1,
        'data': jsonEncode({'type': 'task_notification', 'task_id': 'T-1'}),
        'reference_doctype': null,
      });
      expect(n.isRead, isTrue);
      expect(n.data['task_id'], 'T-1');
      expect(n.referenceDoctype, isNull);
      expect(n.title, '');
      // No cursor from the server: built from sent_at and name.
      expect(n.cursor, '2026-12-01 08:00:00|x');
      expect(n.isAboutOrder, isFalse);
    });

    test('an unreadable payload or date does not throw', () {
      final n = AppNotification.fromJson({
        'name': 'y',
        'sent_at': 'not a date',
        'data': '{broken',
      });
      expect(n.sentAt, isNull);
      expect(n.data, isEmpty);
    });

    test('routingData fills the type and the invoice from the row', () {
      final n = AppNotification.fromJson({
        'name': 'z',
        'type': 'new_invoice',
        'reference_doctype': 'Sales Invoice',
        'reference_name': 'ACC-SINV-1',
        'data': <String, dynamic>{},
      });
      expect(n.routingData, {
        'type': 'new_invoice',
        'invoice_id': 'ACC-SINV-1',
      });
    });
  });

  test('NotificationPage parses items, has_more and unread_count', () {
    final page = NotificationPage.fromJson({
      'items': [notificationRow('a'), notificationRow('b', isRead: true)],
      'has_more': 1,
      'unread_count': '7',
    });
    expect(page.items.map((n) => n.name), ['a', 'b']);
    expect(page.hasMore, isTrue);
    expect(page.unreadCount, 7);
  });

  group('notificationTapRoute (shared with the tray)', () {
    AppNotification row(Map<String, dynamic> data, {String? refDoctype}) =>
        AppNotification.fromJson({
          'name': 'r',
          'type': data['type'],
          'data': data,
          'reference_doctype': refDoctype,
        });

    test('a task opens the task', () {
      expect(
        notificationTapRoute(
          row({'type': 'task_notification', 'task_id': 'T-9'}),
        ),
        AppRoutes.taskDetailFor('T-9'),
      );
    });

    test('a stock handover opens the handovers tab', () {
      expect(
        notificationTapRoute(row({'type': 'stock_handover'})),
        AppRoutes.stockTransferHandovers,
      );
    });

    test('an order push opens the orders board', () {
      expect(
        notificationTapRoute(
          row({'type': 'new_invoice', 'invoice_id': 'ACC-SINV-1'}),
        ),
        AppRoutes.kanban,
      );
      expect(
        notificationTapRoute(
          row({'type': 'ofd_negative_stock'}, refDoctype: 'Sales Invoice'),
        ),
        AppRoutes.kanban,
      );
    });

    test('an unknown type opens nothing', () {
      expect(notificationTapRoute(row({'type': 'shift_started'})), isNull);
    });
  });

  group('NotificationHistoryRepository', () {
    test('unwraps message and sends paging arguments', () async {
      final log = <RequestOptions>[];
      final repo = NotificationHistoryRepository(
        fakeDio(
          (o) => {
            'message': {
              'items': [notificationRow('a')],
              'has_more': false,
              'unread_count': 1,
            },
          },
          log: log,
        ),
      );
      final page = await repo.getNotifications(
        limit: 500,
        before: 'c|x',
        unreadOnly: true,
      );
      expect(page.items.single.name, 'a');
      expect(page.unreadCount, 1);
      final q = log.single.queryParameters;
      expect(
        log.single.path,
        NotificationHistoryRepository.getNotificationsEndpoint,
      );
      expect(q['limit'], 100, reason: 'capped at the server maximum');
      expect(q['before'], 'c|x');
      expect(q['unread_only'], 1);
    });

    test('mark_read sends the names as a JSON list', () async {
      final log = <RequestOptions>[];
      final repo = NotificationHistoryRepository(
        fakeDio(
          (o) => {
            'message': {'updated': 2, 'unread_count': 3},
          },
          log: log,
        ),
      );
      final result = await repo.markRead(['a', 'b']);
      expect(result.updated, 2);
      expect(result.unreadCount, 3);
      expect(log.single.method, 'POST');
      expect((log.single.data as Map)['names'], '["a","b"]');
    });

    test('get_unread_count reads unread_count', () async {
      final repo = NotificationHistoryRepository(
        fakeDio(
          (o) => {
            'message': {'unread_count': 4},
          },
        ),
      );
      expect(await repo.getUnreadCount(), 4);
    });

    test(
      'an older server (method missing) is reported as unavailable',
      () async {
        final missing = [
          (RequestOptions o) => frappeError(o, 404, {}),
          (RequestOptions o) => frappeError(o, 417, {
            'exc_type': 'ValidationError',
            'exception':
                'frappe.exceptions.ValidationError: Failed to get method for '
                'command jarz_pos.api.notification_history.get_unread_count '
                "with No module named 'jarz_pos.api.notification_history'",
          }),
          (RequestOptions o) =>
              frappeError(o, 500, {'exc_type': 'ModuleNotFoundError'}),
          (RequestOptions o) => frappeError(o, 403, {
            'exc_type': 'PermissionError',
            'exception': 'Function is not whitelisted',
          }),
        ];
        for (final answer in missing) {
          final repo = NotificationHistoryRepository(fakeDio(answer));
          await expectLater(
            repo.getUnreadCount(),
            throwsA(isA<NotificationHistoryUnavailable>()),
          );
        }
      },
    );

    test('a real server error is NOT treated as missing', () async {
      final repo = NotificationHistoryRepository(
        fakeDio(
          (o) => frappeError(o, 500, {
            'exc_type': 'OperationalError',
            'exception': 'Deadlock found',
          }),
        ),
      );
      await expectLater(
        repo.getUnreadCount(),
        throwsA(isNot(isA<NotificationHistoryUnavailable>())),
      );
    });

    test('a network failure is NOT treated as missing', () async {
      final repo = NotificationHistoryRepository(
        fakeDio(
          (o) => DioException(
            requestOptions: o,
            type: DioExceptionType.connectionError,
          ),
        ),
      );
      await expectLater(
        repo.getUnreadCount(),
        throwsA(isNot(isA<NotificationHistoryUnavailable>())),
      );
    });
  });
}
