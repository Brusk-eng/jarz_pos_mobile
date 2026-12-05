import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/router.dart' show currentAuthStateProvider;
import 'package:jarz_pos/src/features/notifications/data/notification_history_repository.dart';
import 'package:jarz_pos/src/features/notifications/data/notification_models.dart';
import 'package:jarz_pos/src/features/notifications/state/notification_providers.dart';

import 'notification_fakes.dart';

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

ProviderContainer _container(FakeNotificationRepository repo) {
  final container = ProviderContainer(
    overrides: [
      notificationHistoryRepositoryProvider.overrideWithValue(repo),
      currentAuthStateProvider.overrideWith((ref) => true),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

List<Map<String, dynamic>> _rows() => [
  notificationRow('o1', category: 'orders', type: 'new_invoice'),
  notificationRow('o2', category: 'orders', type: 'new_invoice', isRead: true),
  notificationRow('s1', category: 'stock', type: 'stock_handover'),
  notificationRow('t1', category: 'tasks', isRead: true),
  notificationRow('x1', category: 'other', type: 'something_new'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('parsing', () {
    test('an item carries its category', () {
      final n = AppNotification.fromJson(
        notificationRow('a', category: 'stock'),
      );
      expect(n.category, 'stock');
    });

    test('an older server: no category on items, no categories', () {
      final page = NotificationPage.fromJson({
        'items': [notificationRow('a')],
        'has_more': false,
        'unread_count': 1,
      });
      expect(page.items.single.category, '');
      expect(page.categories, isEmpty);
    });

    test('categories keep the server order and skip keyless entries', () {
      final page = NotificationPage.fromJson({
        'items': [],
        'categories': [
          {'key': 'orders', 'total': 120, 'unread': 4},
          {'total': 3},
          {'key': 'chat', 'total': '2', 'unread': 0},
          'junk',
        ],
      });
      expect(page.categories.map((c) => c.key), ['orders', 'chat']);
      expect(page.categories.first.total, 120);
      expect(page.categories.first.unread, 4);
      expect(page.categories.last.total, 2);
    });
  });

  group('repository', () {
    test('get_notifications sends category only when one is picked', () async {
      final log = <RequestOptions>[];
      final repo = NotificationHistoryRepository(
        fakeDio(
          (o) => {
            'message': {'items': []},
          },
          log: log,
        ),
      );
      await repo.getNotifications(category: 'orders', unreadOnly: true);
      await repo.getNotifications();
      expect(log[0].queryParameters['category'], 'orders');
      expect(log[0].queryParameters['unread_only'], 1);
      expect(log[1].queryParameters.containsKey('category'), isFalse);
    });

    test('mark_push_read posts history_key and the data as JSON', () async {
      final log = <RequestOptions>[];
      final repo = NotificationHistoryRepository(
        fakeDio(
          (o) => {
            'message': {'updated': 1, 'unread_count': 2},
          },
          log: log,
        ),
      );
      final result = await repo.markPushRead(
        historyKey: 'ACC-SINV-1',
        data: {'type': 'new_invoice'},
      );
      expect(result.updated, 1);
      expect(result.unreadCount, 2);
      expect(
        log.single.path,
        NotificationHistoryRepository.markPushReadEndpoint,
      );
      final body = log.single.data as Map;
      expect(body['history_key'], 'ACC-SINV-1');
      expect(body['data'], '{"type":"new_invoice"}');
    });

    test('mark_push_read on an older server is unavailable', () async {
      final repo = NotificationHistoryRepository(
        fakeDio(
          (o) => frappeError(o, 417, {
            'exception':
                'ValidationError: Failed to get method for command '
                'jarz_pos.api.notification_history.mark_push_read',
          }),
        ),
      );
      await expectLater(
        repo.markPushRead(historyKey: 'k'),
        throwsA(isA<NotificationHistoryUnavailable>()),
      );
    });
  });

  group('list filter', () {
    test('chips come from the response categories', () async {
      final repo = FakeNotificationRepository(_rows());
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      final cats = container.read(notificationsListProvider).categories;
      expect(cats.map((c) => c.key), ['orders', 'stock', 'tasks', 'other']);
      expect(cats.first.total, 2);
      expect(cats.first.unread, 1);
    });

    test('picking a category reloads page 1 with category', () async {
      final repo = FakeNotificationRepository(_rows());
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      final notifier = container.read(notificationsListProvider.notifier);
      await notifier.setCategory('orders');
      var state = container.read(notificationsListProvider);
      expect(state.category, 'orders');
      expect(repo.listCalls.last['category'], 'orders');
      expect(repo.listCalls.last['before'], isNull);
      expect(state.items.map((n) => n.name), ['o1', 'o2']);
      // Counts describe the whole history, not the filter.
      expect(state.categories.length, 4);

      // Combined with unread only.
      await notifier.setUnreadOnly(true);
      state = container.read(notificationsListProvider);
      expect(repo.listCalls.last['category'], 'orders');
      expect(repo.listCalls.last['unreadOnly'], isTrue);
      expect(state.items.map((n) => n.name), ['o1']);

      // Back to All.
      await notifier.setCategory(null);
      state = container.read(notificationsListProvider);
      expect(state.category, isNull);
      expect(repo.listCalls.last['category'], isNull);
      expect(state.items.map((n) => n.name), ['o1', 's1', 'x1']);
    });

    test('the next page keeps the category', () async {
      final repo = FakeNotificationRepository([
        for (var i = 0; i < 5; i++)
          notificationRow(
            'o$i',
            category: 'orders',
            sentAt: '2026-12-05 1$i:00:00',
          ),
        notificationRow('s1', category: 'stock'),
      ], pageSize: 2);
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();
      final notifier = container.read(notificationsListProvider.notifier);
      await notifier.setCategory('orders');
      await notifier.loadMore();
      expect(repo.listCalls.last['category'], 'orders');
      expect(repo.listCalls.last['before'], isNotNull);
    });

    test('marking a row read lowers its chip count', () async {
      final repo = FakeNotificationRepository(_rows());
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      final notifier = container.read(notificationsListProvider.notifier);
      final o1 = container
          .read(notificationsListProvider)
          .items
          .firstWhere((n) => n.name == 'o1');
      await notifier.markRead(o1);
      final orders = container
          .read(notificationsListProvider)
          .categories
          .firstWhere((c) => c.key == 'orders');
      expect(orders.unread, 0);

      await notifier.markAllRead();
      expect(
        container
            .read(notificationsListProvider)
            .categories
            .every((c) => c.unread == 0),
        isTrue,
      );
    });

    test('an older server: no categories, list still works', () async {
      final repo = FakeNotificationRepository(_rows(), sendCategories: false);
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();
      final state = container.read(notificationsListProvider);
      expect(state.categories, isEmpty);
      expect(state.items, hasLength(5));
    });
  });

  group('PushReadReporter', () {
    test(
      'signed in: marks the row, moves the bell, refreshes an open list',
      () async {
        final repo = FakeNotificationRepository([
          notificationRow('o1', category: 'orders', historyKey: 'K1'),
          notificationRow('o2', category: 'orders'),
        ]);
        final container = _container(repo);
        final sub = container.listen(notificationsListProvider, (_, _) {});
        addTearDown(sub.close);
        await _settle();
        expect(container.read(notificationBadgeProvider).unread, 2);
        final listCallsBefore = repo.listCalls.length;

        await container.read(pushReadReporterProvider).report({
          'type': 'new_invoice',
          'history_key': 'K1',
        });
        await _settle();

        expect(repo.markPushReadCalls.single['history_key'], 'K1');
        expect(container.read(notificationBadgeProvider).unread, 1);
        expect(repo.listCalls.length, listCallsBefore + 1);
        final o1 = container
            .read(notificationsListProvider)
            .items
            .firstWhere((n) => n.name == 'o1');
        expect(o1.isRead, isTrue, reason: 'the open page shows it read');
      },
    );

    test('a cold-start tap before sign-in waits, then goes out', () async {
      final repo = FakeNotificationRepository([
        notificationRow('o1', historyKey: 'K1'),
      ]);
      final container = ProviderContainer(
        overrides: [
          notificationHistoryRepositoryProvider.overrideWithValue(repo),
          currentAuthStateProvider.overrideWith((ref) => false),
        ],
      );
      addTearDown(container.dispose);
      final auth = container.read(currentAuthStateProvider.notifier);

      await container.read(pushReadReporterProvider).report({
        'type': 'task_notification',
        'history_key': 'K1',
      });
      expect(repo.markPushReadCalls, isEmpty);

      auth.state = true;
      await _settle();
      expect(repo.markPushReadCalls.single['history_key'], 'K1');
    });

    test('nothing to report for a non-Jarz payload', () async {
      final repo = FakeNotificationRepository(const []);
      final container = _container(repo);
      await container.read(pushReadReporterProvider).report({
        'google.message_id': '0:1',
        'profile': 'x',
      });
      expect(repo.markPushReadCalls, isEmpty);
    });

    test('endpoint missing: no throw, bell untouched', () async {
      final repo = FakeNotificationRepository([notificationRow('o1')])
        ..markPushReadMissing = true;
      final container = _container(repo);
      container.read(notificationBadgeProvider);
      await _settle();
      await container.read(pushReadReporterProvider).report({
        'type': 'new_invoice',
        'history_key': 'K1',
      });
      expect(repo.markPushReadCalls, hasLength(1));
      final badge = container.read(notificationBadgeProvider);
      expect(badge.showBell, isTrue);
      expect(badge.unread, 1);
    });

    test('pushReadPayload drops Firebase transport keys', () {
      expect(
        pushReadPayload({
          'type': 'x',
          'google.sent_time': '1',
          'gcm.n.e': '1',
          'history_key': 'k',
        }),
        {'type': 'x', 'history_key': 'k'},
      );
      expect(pushReadPayload({'from': 'y'}), isNull);
    });
  });
}
