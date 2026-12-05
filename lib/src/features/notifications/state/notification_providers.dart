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
    this.category,
    this.categories = const [],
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

  /// The selected category chip; null = All.
  final String? category;

  /// The chips: categories the user has rows in, with whole-history counts.
  /// Empty on a server without categories (then no chips are drawn).
  final List<NotificationCategoryCount> categories;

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
    String? category,
    bool clearCategory = false,
    List<NotificationCategoryCount>? categories,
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
    category: clearCategory ? null : (category ?? this.category),
    categories: categories ?? this.categories,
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
        category: state.category,
      );
      if (_disposed || generation != _generation) return;
      badge.setUnread(page.unreadCount);
      _set(
        state.copyWith(
          items: page.items,
          hasMore: page.hasMore,
          loading: false,
          unavailable: false,
          categories: page.categories,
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
        category: current.category,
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
          categories: page.categories,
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

  /// Picks a category chip ([key] null = All) and reloads page 1. Combines
  /// with "unread only".
  Future<void> setCategory(String? key) async {
    final next = (key?.trim().isEmpty ?? true) ? null : key!.trim();
    if (next == state.category) return;
    _set(
      state.copyWith(
        category: next,
        clearCategory: next == null,
        items: const [],
        hasMore: false,
      ),
    );
    await refresh();
  }

  /// Marks one row read: at once on screen and on the bell, then on the
  /// server. A failure puts the row back to unread, silently.
  Future<void> markRead(AppNotification item) async {
    if (item.isRead) return;
    final badge = ref.read(notificationBadgeProvider.notifier);
    _replace(item.name, (n) => n.copyWith(isRead: true));
    _adjustCategoryUnread(item.category, -1);
    badge.decrement();
    try {
      final result = await _repo.markRead([item.name]);
      badge.setUnread(result.unreadCount);
    } catch (_) {
      _replace(item.name, (n) => n.copyWith(isRead: false));
      _adjustCategoryUnread(item.category, 1);
      unawaited(badge.refresh());
    }
  }

  /// Marks every row read. Rethrows so the screen can say it failed.
  Future<void> markAllRead() async {
    final before = state.items;
    final beforeCategories = state.categories;
    final badge = ref.read(notificationBadgeProvider.notifier);
    _set(
      state.copyWith(
        items: [
          for (final n in before) n.isRead ? n : n.copyWith(isRead: true),
        ],
        categories: [for (final c in beforeCategories) c.copyWith(unread: 0)],
      ),
    );
    try {
      final result = await _repo.markAllRead();
      badge.setUnread(result.unreadCount);
    } catch (_) {
      if (!_disposed) {
        _set(state.copyWith(items: before, categories: beforeCategories));
      }
      rethrow;
    }
  }

  /// Moves one chip's unread count by [delta] (never below zero).
  void _adjustCategoryUnread(String key, int delta) {
    if (_disposed || key.isEmpty) return;
    _set(
      state.copyWith(
        categories: [
          for (final c in state.categories)
            c.key == key
                ? c.copyWith(unread: (c.unread + delta).clamp(0, 1 << 30))
                : c,
        ],
      ),
    );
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

// ─────────────────────────────────────────────────────────────────────────
// Tray tap -> history row read
// ─────────────────────────────────────────────────────────────────────────

/// Marks a tapped push's history row read on the server, so the bell and the
/// Notifications page agree with what the user has already opened.
final pushReadReporterProvider = Provider<PushReadReporter>((ref) {
  final reporter = PushReadReporter(ref);
  // A cold-start tap arrives before the session is confirmed; it waits here
  // and goes out once the user is signed in.
  ref.listen<bool>(currentAuthStateProvider, (_, signedIn) {
    if (signedIn) unawaited(reporter.flush());
  });
  return reporter;
});

/// How long the same push is not reported twice. One tap can reach the app
/// twice (the launch intent and `getInitialMessage` / `onMessageOpenedApp`).
const kPushReadDedupeWindow = Duration(minutes: 1);

class PushReadReporter {
  PushReadReporter(this._ref, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Ref _ref;
  final DateTime Function() _clock;
  final List<Map<String, dynamic>> _pending = [];
  final Map<String, DateTime> _recent = {};

  /// Fire-and-forget from the push bridge: never throws, never shows
  /// anything. A server without `mark_push_read` is ignored silently.
  Future<void> report(Map<String, dynamic> data) async {
    try {
      final payload = pushReadPayload(data);
      if (payload == null) return;
      final dedupeKey = _dedupeKey(payload);
      final now = _clock();
      _recent.removeWhere(
        (_, at) => now.difference(at) > kPushReadDedupeWindow,
      );
      if (_recent.containsKey(dedupeKey)) return;
      _recent[dedupeKey] = now;

      if (!_ref.read(currentAuthStateProvider)) {
        _pending.add(payload);
        return;
      }
      await _send(payload);
    } catch (_) {
      // A read mark must never break push handling.
    }
  }

  /// Sends what waited for sign-in.
  Future<void> flush() async {
    if (_pending.isEmpty) return;
    final queued = List<Map<String, dynamic>>.of(_pending);
    _pending.clear();
    for (final payload in queued) {
      try {
        await _send(payload);
      } catch (_) {
        // Ignored, as in [report].
      }
    }
  }

  Future<void> _send(Map<String, dynamic> payload) async {
    final historyKey = (payload['history_key'] ?? '').toString().trim();
    try {
      final result = await _ref
          .read(notificationHistoryRepositoryProvider)
          .markPushRead(
            historyKey: historyKey.isEmpty ? null : historyKey,
            data: payload,
          );
      if (_ref.exists(notificationBadgeProvider)) {
        _ref
            .read(notificationBadgeProvider.notifier)
            .setUnread(result.unreadCount);
      }
    } on NotificationHistoryUnavailable {
      // Older server: nothing to mark.
      return;
    } catch (_) {
      // Offline or a server hiccup: the row simply stays unread.
      return;
    }
    // An open Notifications page re-reads, so the row shows as read.
    if (_ref.exists(notificationsListProvider)) {
      unawaited(_ref.read(notificationsListProvider.notifier).refresh());
    }
  }

  static String _dedupeKey(Map<String, dynamic> payload) {
    final key = (payload['history_key'] ?? '').toString().trim();
    if (key.isNotEmpty) return 'k:$key';
    final entries = payload.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return 'd:${entries.map((e) => '${e.key}=${e.value}').join('&')}';
  }
}

/// The data map to send for a tapped push, or null when it is not a Jarz
/// push at all (no `history_key` and no `type`). Firebase's own transport
/// keys (`google.*`, `gcm.*`), which the launch intent carries alongside the
/// payload, are dropped.
///
/// Known gap: a push the app draws natively while it is open (approvals
/// channel, `OrderAlertNative.kt`) forwards only selected extras, not
/// `history_key`, so its tap usually matches no row. Adding
/// `putExtra("history_key", …)` there is a Kotlin change: ship it with the
/// next full APK, not in a Shorebird patch.
Map<String, dynamic>? pushReadPayload(Map<String, dynamic> data) {
  final out = <String, dynamic>{
    for (final e in data.entries)
      if (!e.key.startsWith('google.') &&
          !e.key.startsWith('gcm.') &&
          e.value != null)
        e.key: e.value is String || e.value is num || e.value is bool
            ? e.value
            : e.value.toString(),
  };
  final key = (out['history_key'] ?? '').toString().trim();
  final type = (out['type'] ?? '').toString().trim();
  if (key.isEmpty && type.isEmpty) return null;
  return out;
}
