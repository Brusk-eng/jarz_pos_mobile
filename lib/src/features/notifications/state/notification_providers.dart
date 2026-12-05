import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/router.dart' show currentAuthStateProvider;
import '../data/notification_history_repository.dart';
import '../data/notification_models.dart';

/// "Now", injectable so the Today / Yesterday grouping is testable.
final notificationsClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// How long after a push the bell re-reads the count. The server records the
/// history row only AFTER the push has gone out, so asking at once would
/// often miss the very notification that triggered the refresh.
const kNotificationBadgePushDelay = Duration(seconds: 3);

// ─────────────────────────────────────────────────────────────────────────
// Bell badge
// ─────────────────────────────────────────────────────────────────────────

class NotificationBadgeState {
  const NotificationBadgeState({this.available, this.unread = 0});

  /// null: not known yet; false: the server has no notification history (an
  /// older backend) - the bell stays hidden; true: the bell shows.
  final bool? available;
  final int unread;

  bool get showBell => available == true;
}

/// The unread count behind every bell. Kept alive for the session; re-reads
/// on sign-in, on app resume, after a push and when the Notifications page
/// closes. Never surfaces an error: a missing endpoint hides the bell, any
/// other failure keeps the last known count until the next refresh.
final notificationBadgeProvider =
    NotifierProvider<NotificationBadgeNotifier, NotificationBadgeState>(
      NotificationBadgeNotifier.new,
    );

class NotificationBadgeNotifier extends Notifier<NotificationBadgeState> {
  Future<void>? _inFlight;
  Timer? _soon;
  AppLifecycleListener? _lifecycle;
  int _generation = 0;

  @override
  NotificationBadgeState build() {
    final authenticated = ref.watch(currentAuthStateProvider);
    _generation++;
    _inFlight = null;
    ref.onDispose(() {
      _soon?.cancel();
      _soon = null;
      _lifecycle?.dispose();
      _lifecycle = null;
    });
    if (!authenticated) return const NotificationBadgeState();

    _lifecycle = AppLifecycleListener(onResume: () => unawaited(refresh()));
    // App start / sign-in.
    Future.microtask(refresh);
    return const NotificationBadgeState();
  }

  /// Re-reads the unread count. Concurrent calls share one request.
  Future<void> refresh() {
    final running = _inFlight;
    if (running != null) return running;
    late final Future<void> request;
    request = _load().whenComplete(() {
      if (identical(_inFlight, request)) _inFlight = null;
    });
    return _inFlight = request;
  }

  /// [refresh], a moment later, collapsing a burst of pushes into one call.
  void refreshSoon([Duration delay = kNotificationBadgePushDelay]) {
    _soon?.cancel();
    _soon = Timer(delay, () {
      _soon = null;
      unawaited(refresh());
    });
  }

  /// A count the server just returned with another answer (a page, a mark).
  void setUnread(int count) {
    state = NotificationBadgeState(
      available: true,
      unread: count < 0 ? 0 : count,
    );
  }

  /// Optimistic step for one row marked read on this device.
  void decrement() {
    if (state.unread > 0) {
      state = NotificationBadgeState(
        available: state.available,
        unread: state.unread - 1,
      );
    }
  }

  /// The server answered "no such method": hide the bell.
  void markUnavailable() {
    state = const NotificationBadgeState(available: false);
  }

  Future<void> _load() async {
    if (!ref.read(currentAuthStateProvider)) return;
    final generation = _generation;
    try {
      final count = await ref
          .read(notificationHistoryRepositoryProvider)
          .getUnreadCount();
      if (generation != _generation) return;
      setUnread(count);
    } on NotificationHistoryUnavailable {
      if (generation != _generation) return;
      markUnavailable();
    } catch (_) {
      // Offline or a server hiccup: keep what the bell shows now.
    }
  }
}

/// Called by the push bridge for every push (foreground FCM, a tray tap, a
/// web realtime order). Only moves a bell that already exists, so it never
/// starts a request in an app that shows no bell.
void refreshNotificationBadgeAfterPush(Ref ref) {
  try {
    if (ref.exists(notificationBadgeProvider)) {
      ref.read(notificationBadgeProvider.notifier).refreshSoon();
    }
  } catch (_) {
    // A badge refresh must never break push handling.
  }
}

// ─────────────────────────────────────────────────────────────────────────
// The list
// ─────────────────────────────────────────────────────────────────────────

const kNotificationsPageSize = 30;

class NotificationsListState {
  const NotificationsListState({
    this.items = const [],
    this.hasMore = false,
    this.unreadOnly = false,
    this.loading = true,
    this.loadingMore = false,
    this.error,
    this.loadMoreError,
    this.unavailable = false,
  });

  final List<AppNotification> items;
  final bool hasMore;
  final bool unreadOnly;

  /// The first page (or a refresh of it) is on its way.
  final bool loading;
  final bool loadingMore;

  /// The first page failed (nothing to show).
  final Object? error;

  /// The next page failed; the rows already shown stay.
  final Object? loadMoreError;

  /// The server has no notification history.
  final bool unavailable;

  bool get hasUnread => items.any((n) => !n.isRead);

  NotificationsListState copyWith({
    List<AppNotification>? items,
    bool? hasMore,
    bool? unreadOnly,
    bool? loading,
    bool? loadingMore,
    Object? error,
    bool clearError = false,
    Object? loadMoreError,
    bool clearLoadMoreError = false,
    bool? unavailable,
  }) => NotificationsListState(
    items: items ?? this.items,
    hasMore: hasMore ?? this.hasMore,
    unreadOnly: unreadOnly ?? this.unreadOnly,
    loading: loading ?? this.loading,
    loadingMore: loadingMore ?? this.loadingMore,
    error: clearError ? null : (error ?? this.error),
    loadMoreError: clearLoadMoreError
        ? null
        : (loadMoreError ?? this.loadMoreError),
    unavailable: unavailable ?? this.unavailable,
  );
}

final notificationsListProvider =
    NotifierProvider.autoDispose<
      NotificationsListNotifier,
      NotificationsListState
    >(NotificationsListNotifier.new);

class NotificationsListNotifier
    extends AutoDisposeNotifier<NotificationsListState> {
  int _generation = 0;
  bool _disposed = false;

  NotificationHistoryRepository get _repo =>
      ref.read(notificationHistoryRepositoryProvider);

  @override
  NotificationsListState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    Future.microtask(refresh);
    return const NotificationsListState();
  }

  void _set(NotificationsListState next) {
    if (!_disposed) state = next;
  }

  /// First page again (pull-to-refresh, the toggle, a retry).
  Future<void> refresh() async {
    final generation = ++_generation;
    final badge = ref.read(notificationBadgeProvider.notifier);
    _set(
      state.copyWith(
        loading: true,
        clearError: true,
        clearLoadMoreError: true,
        loadingMore: false,
      ),
    );
    try {
      final page = await _repo.getNotifications(
        limit: kNotificationsPageSize,
        unreadOnly: state.unreadOnly,
      );
      if (_disposed || generation != _generation) return;
      badge.setUnread(page.unreadCount);
      _set(
        state.copyWith(
          items: page.items,
          hasMore: page.hasMore,
          loading: false,
          unavailable: false,
        ),
      );
    } on NotificationHistoryUnavailable {
      if (_disposed || generation != _generation) return;
      badge.markUnavailable();
      _set(
        state.copyWith(
          items: const [],
          hasMore: false,
          loading: false,
          unavailable: true,
        ),
      );
    } catch (error) {
      if (_disposed || generation != _generation) return;
      _set(state.copyWith(loading: false, error: error));
    }
  }

  /// The next page, after the last row shown.
  Future<void> loadMore() async {
    final current = state;
    if (!current.hasMore ||
        current.loading ||
        current.loadingMore ||
        current.items.isEmpty) {
      return;
    }
    final generation = _generation;
    final badge = ref.read(notificationBadgeProvider.notifier);
    _set(current.copyWith(loadingMore: true, clearLoadMoreError: true));
    try {
      final page = await _repo.getNotifications(
        limit: kNotificationsPageSize,
        before: current.items.last.cursor,
        unreadOnly: current.unreadOnly,
      );
      if (_disposed || generation != _generation) return;
      badge.setUnread(page.unreadCount);
      final seen = {for (final n in state.items) n.name};
      _set(
        state.copyWith(
          items: [
            ...state.items,
            for (final n in page.items)
              if (seen.add(n.name)) n,
          ],
          hasMore: page.hasMore,
          loadingMore: false,
        ),
      );
    } catch (error) {
      if (_disposed || generation != _generation) return;
      _set(state.copyWith(loadingMore: false, loadMoreError: error));
    }
  }

  Future<void> setUnreadOnly(bool value) async {
    if (value == state.unreadOnly) return;
    _set(state.copyWith(unreadOnly: value, items: const [], hasMore: false));
    await refresh();
  }

  /// Marks one row read: at once on screen and on the bell, then on the
  /// server. A failure puts the row back to unread, silently.
  Future<void> markRead(AppNotification item) async {
    if (item.isRead) return;
    final badge = ref.read(notificationBadgeProvider.notifier);
    _replace(item.name, (n) => n.copyWith(isRead: true));
    badge.decrement();
    try {
      final result = await _repo.markRead([item.name]);
      badge.setUnread(result.unreadCount);
    } catch (_) {
      _replace(item.name, (n) => n.copyWith(isRead: false));
      unawaited(badge.refresh());
    }
  }

  /// Marks every row read. Rethrows so the screen can say it failed.
  Future<void> markAllRead() async {
    final before = state.items;
    final badge = ref.read(notificationBadgeProvider.notifier);
    _set(
      state.copyWith(
        items: [
          for (final n in before) n.isRead ? n : n.copyWith(isRead: true),
        ],
      ),
    );
    try {
      final result = await _repo.markAllRead();
      badge.setUnread(result.unreadCount);
    } catch (_) {
      if (!_disposed) _set(state.copyWith(items: before));
      rethrow;
    }
  }

  void _replace(String name, AppNotification Function(AppNotification) f) {
    if (_disposed) return;
    _set(
      state.copyWith(
        items: [for (final n in state.items) n.name == name ? f(n) : n],
      ),
    );
  }
}
