import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/router.dart' show currentAuthStateProvider;
import 'package:jarz_pos/src/features/notifications/data/notification_history_repository.dart';
import 'package:jarz_pos/src/features/notifications/state/notification_providers.dart';

import 'notification_fakes.dart';

/// Lets the provider's start-up microtask and the fake's futures settle.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

ProviderContainer _container(
  FakeNotificationRepository repo, {
  bool authenticated = true,
}) {
  final container = ProviderContainer(
    overrides: [
      notificationHistoryRepositoryProvider.overrideWithValue(repo),
      currentAuthStateProvider.overrideWith((ref) => authenticated),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

List<Map<String, dynamic>> _rows(int count, {int readFrom = 1 << 30}) => [
  for (var i = 0; i < count; i++)
    notificationRow(
      'n$i',
      // Newest first: n0 is the latest.
      sentAt:
          '2026-12-05 ${(23 - i ~/ 60).toString().padLeft(2, '0')}:'
          '${(59 - i % 60).toString().padLeft(2, '0')}:00',
      isRead: i >= readFrom,
    ),
];

void main() {
  // The badge listens for app resume through the widgets binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  group('notification badge', () {
    test('reads the unread count at start', () async {
      final repo = FakeNotificationRepository(_rows(5, readFrom: 3));
      final container = _container(repo);
      expect(
        container.read(notificationBadgeProvider).showBell,
        isFalse,
        reason: 'hidden until the server answers',
      );
      await _settle();
      final state = container.read(notificationBadgeProvider);
      expect(state.showBell, isTrue);
      expect(state.unread, 3);
    });

    test('endpoint missing (older server) hides the bell, silently', () async {
      final repo = FakeNotificationRepository(_rows(2))..unavailable = true;
      final container = _container(repo);
      container.read(notificationBadgeProvider);
      await _settle();
      final state = container.read(notificationBadgeProvider);
      expect(state.available, isFalse);
      expect(state.showBell, isFalse);
    });

    test('a network failure keeps the last known count', () async {
      final repo = FakeNotificationRepository(_rows(4));
      final container = _container(repo);
      container.read(notificationBadgeProvider);
      await _settle();
      expect(container.read(notificationBadgeProvider).unread, 4);

      repo.failWith = Exception('offline');
      await container.read(notificationBadgeProvider.notifier).refresh();
      final state = container.read(notificationBadgeProvider);
      expect(state.showBell, isTrue);
      expect(state.unread, 4);
    });

    test('signed out: no request, no bell', () async {
      final repo = FakeNotificationRepository(_rows(2));
      final container = _container(repo, authenticated: false);
      container.read(notificationBadgeProvider);
      await _settle();
      expect(repo.unreadCountCalls, 0);
      expect(container.read(notificationBadgeProvider).showBell, isFalse);
    });

    test('concurrent refreshes share one request', () async {
      final repo = FakeNotificationRepository(_rows(2));
      final container = _container(repo);
      container.read(notificationBadgeProvider);
      await _settle();
      final before = repo.unreadCountCalls;
      final notifier = container.read(notificationBadgeProvider.notifier);
      await Future.wait([notifier.refresh(), notifier.refresh()]);
      expect(repo.unreadCountCalls, before + 1);
    });

    test('a push refreshes the bell a moment later', () async {
      final repo = FakeNotificationRepository(_rows(1));
      final container = _container(repo);
      container.read(notificationBadgeProvider);
      await _settle();
      expect(container.read(notificationBadgeProvider).unread, 1);

      repo.rows.insert(0, repo.rows.first.copyWith(isRead: false));
      container
          .read(notificationBadgeProvider.notifier)
          .refreshSoon(const Duration(milliseconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await _settle();
      expect(container.read(notificationBadgeProvider).unread, 2);
    });
  });

  group('notifications list', () {
    test('loads the first page and pages on with the last cursor', () async {
      final repo = FakeNotificationRepository(_rows(5), pageSize: 2);
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      var state = container.read(notificationsListProvider);
      expect(state.items.map((n) => n.name), ['n0', 'n1']);
      expect(state.hasMore, isTrue);
      expect(repo.listCalls.single['before'], isNull);

      final notifier = container.read(notificationsListProvider.notifier);
      await notifier.loadMore();
      state = container.read(notificationsListProvider);
      expect(state.items.map((n) => n.name), ['n0', 'n1', 'n2', 'n3']);
      expect(repo.listCalls.last['before'], repo.rows[1].cursor);

      await notifier.loadMore();
      state = container.read(notificationsListProvider);
      expect(state.items.map((n) => n.name), ['n0', 'n1', 'n2', 'n3', 'n4']);
      expect(state.hasMore, isFalse);

      // Nothing more to ask for.
      final calls = repo.listCalls.length;
      await notifier.loadMore();
      expect(repo.listCalls.length, calls);
    });

    test('a page also updates the bell count', () async {
      final repo = FakeNotificationRepository(_rows(3, readFrom: 1));
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();
      expect(container.read(notificationBadgeProvider).unread, 1);
    });

    test('unread only re-reads the first page with the filter', () async {
      final repo = FakeNotificationRepository(_rows(4, readFrom: 2));
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      await container
          .read(notificationsListProvider.notifier)
          .setUnreadOnly(true);
      final state = container.read(notificationsListProvider);
      expect(state.unreadOnly, isTrue);
      expect(repo.listCalls.last['unreadOnly'], isTrue);
      expect(state.items.map((n) => n.name), ['n0', 'n1']);
    });

    test('mark read: row and bell update, server told once', () async {
      final repo = FakeNotificationRepository(_rows(3));
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();
      expect(container.read(notificationBadgeProvider).unread, 3);

      final notifier = container.read(notificationsListProvider.notifier);
      final first = container.read(notificationsListProvider).items.first;
      await notifier.markRead(first);

      final state = container.read(notificationsListProvider);
      expect(state.items.first.isRead, isTrue);
      expect(repo.markReadCalls, [
        ['n0'],
      ]);
      expect(container.read(notificationBadgeProvider).unread, 2);

      // Already read: no second call.
      await notifier.markRead(state.items.first);
      expect(repo.markReadCalls.length, 1);
    });

    test('mark read failure puts the row back to unread', () async {
      final repo = FakeNotificationRepository(_rows(2));
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      repo.failMarkWith = Exception('offline');
      final notifier = container.read(notificationsListProvider.notifier);
      await notifier.markRead(
        container.read(notificationsListProvider).items.first,
      );
      expect(
        container.read(notificationsListProvider).items.first.isRead,
        isFalse,
      );
    });

    test('mark all read clears every row and the bell', () async {
      final repo = FakeNotificationRepository(_rows(3));
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      await container.read(notificationsListProvider.notifier).markAllRead();
      final state = container.read(notificationsListProvider);
      expect(state.items.every((n) => n.isRead), isTrue);
      expect(state.hasUnread, isFalse);
      expect(repo.markAllCalls, 1);
      expect(container.read(notificationBadgeProvider).unread, 0);
    });

    test('mark all read failure restores the rows and rethrows', () async {
      final repo = FakeNotificationRepository(_rows(2));
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      repo.failMarkWith = Exception('offline');
      await expectLater(
        container.read(notificationsListProvider.notifier).markAllRead(),
        throwsA(isA<Exception>()),
      );
      expect(
        container.read(notificationsListProvider).items.every((n) => !n.isRead),
        isTrue,
      );
    });

    test(
      'endpoint missing: list says unavailable and the bell hides',
      () async {
        final repo = FakeNotificationRepository(_rows(2))..unavailable = true;
        final container = _container(repo);
        final sub = container.listen(notificationsListProvider, (_, _) {});
        addTearDown(sub.close);
        await _settle();

        final state = container.read(notificationsListProvider);
        expect(state.unavailable, isTrue);
        expect(state.error, isNull, reason: 'not an error to show');
        expect(container.read(notificationBadgeProvider).showBell, isFalse);
      },
    );

    test('a failed first page is an error with nothing shown', () async {
      final repo = FakeNotificationRepository(_rows(2))
        ..failWith = Exception('boom');
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      final state = container.read(notificationsListProvider);
      expect(state.error, isNotNull);
      expect(state.items, isEmpty);
      expect(state.loading, isFalse);
    });

    test('a failed next page keeps the rows already shown', () async {
      final repo = FakeNotificationRepository(_rows(4), pageSize: 2);
      final container = _container(repo);
      final sub = container.listen(notificationsListProvider, (_, _) {});
      addTearDown(sub.close);
      await _settle();

      repo.failWith = Exception('offline');
      await container.read(notificationsListProvider.notifier).loadMore();
      final state = container.read(notificationsListProvider);
      expect(state.items.length, 2);
      expect(state.loadMoreError, isNotNull);
      expect(state.error, isNull);
    });
  });

  test('NotificationHistoryUnavailable is an Exception', () {
    expect(const NotificationHistoryUnavailable(), isA<Exception>());
  });
}
