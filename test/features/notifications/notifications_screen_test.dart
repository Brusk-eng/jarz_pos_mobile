import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/router.dart' show currentAuthStateProvider;
import 'package:jarz_pos/src/features/notifications/data/notification_history_repository.dart';
import 'package:jarz_pos/src/features/notifications/presentation/notification_bell.dart';
import 'package:jarz_pos/src/features/notifications/presentation/notifications_screen.dart';
import 'package:jarz_pos/src/features/notifications/presentation/notifications_strings.dart';
import 'package:jarz_pos/src/features/notifications/state/notification_providers.dart';

import 'notification_fakes.dart';

/// Fixed "now" for the day grouping: Saturday 5 Dec 2026, 20:00.
final _now = DateTime(2026, 12, 5, 20);

Future<void> _pump(
  WidgetTester tester,
  FakeNotificationRepository repo, {
  Locale locale = const Locale('en'),
  Widget? home,
  Size size = const Size(400, 1400),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notificationHistoryRepositoryProvider.overrideWithValue(repo),
        currentAuthStateProvider.overrideWith((ref) => true),
        notificationsClockProvider.overrideWithValue(() => _now),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: home ?? const NotificationsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<Map<String, dynamic>> _mixedDays() => [
  notificationRow(
    'today-unread',
    sentAt: '2026-12-05 19:20:03',
    title: 'Negative stock on dispatch',
    body: 'Order 22233\nKunafa jar: -2\nTiramisu jar: -1',
  ),
  notificationRow(
    'today-read',
    sentAt: '2026-12-05 09:00:00',
    isRead: true,
    title: 'Shift started',
  ),
  notificationRow(
    'yesterday',
    sentAt: '2026-12-04 18:00:00',
    isRead: true,
    title: 'Task due',
  ),
  notificationRow(
    'older',
    sentAt: '2026-11-28 10:00:00',
    isRead: true,
    title: 'Follow-ups due',
  ),
];

void main() {
  testWidgets('groups by day: Today, Yesterday, then the date', (tester) async {
    await _pump(tester, FakeNotificationRepository(_mixedDays()));

    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Saturday 28 November'), findsOneWidget);

    // Headers sit above their rows, newest first.
    final todayY = tester.getTopLeft(find.text('Today')).dy;
    final rowY = tester
        .getTopLeft(find.byKey(const ValueKey('notification-row-today-unread')))
        .dy;
    final yesterdayY = tester.getTopLeft(find.text('Yesterday')).dy;
    final olderY = tester
        .getTopLeft(find.byKey(const ValueKey('notification-row-older')))
        .dy;
    expect(todayY, lessThan(rowY));
    expect(rowY, lessThan(yesterdayY));
    expect(yesterdayY, lessThan(olderY));
  });

  testWidgets('shows the whole multi-line body', (tester) async {
    await _pump(tester, FakeNotificationRepository(_mixedDays()));
    expect(
      find.text('Order 22233\nKunafa jar: -2\nTiramisu jar: -1'),
      findsOneWidget,
    );
  });

  testWidgets('unread rows are highlighted with a dot and bold title', (
    tester,
  ) async {
    await _pump(tester, FakeNotificationRepository(_mixedDays()));

    expect(
      find.byKey(const ValueKey('notification-unread-dot-today-unread')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('notification-unread-dot-today-read')),
      findsNothing,
    );

    final unreadTitle = tester.widget<Text>(
      find.text('Negative stock on dispatch'),
    );
    final readTitle = tester.widget<Text>(find.text('Shift started'));
    expect(unreadTitle.style?.fontWeight, FontWeight.w700);
    expect(readTitle.style?.fontWeight, FontWeight.w500);

    final unreadRow = tester.widget<Material>(
      find.byKey(const ValueKey('notification-row-today-unread')),
    );
    final readRow = tester.widget<Material>(
      find.byKey(const ValueKey('notification-row-today-read')),
    );
    expect(unreadRow.color, isNot(readRow.color));
  });

  testWidgets('tapping an unread row marks it read', (tester) async {
    final repo = FakeNotificationRepository(_mixedDays());
    await _pump(tester, repo);

    // An unknown type: marks read, opens nothing.
    await tester.tap(find.text('Negative stock on dispatch'));
    await tester.pumpAndSettle();

    expect(repo.markReadCalls, [
      ['today-unread'],
    ]);
    expect(
      find.byKey(const ValueKey('notification-unread-dot-today-unread')),
      findsNothing,
    );
  });

  testWidgets('mark all read clears every unread row', (tester) async {
    final repo = FakeNotificationRepository(_mixedDays());
    await _pump(tester, repo);

    await tester.tap(find.byKey(const ValueKey('notifications-mark-all-read')));
    await tester.pumpAndSettle();

    expect(repo.markAllCalls, 1);
    expect(
      find.byKey(const ValueKey('notifications-mark-all-read')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('notification-unread-dot-today-unread')),
      findsNothing,
    );
  });

  testWidgets('empty history shows the empty state', (tester) async {
    await _pump(tester, FakeNotificationRepository(const []));
    expect(find.byKey(const ValueKey('notifications-empty')), findsOneWidget);
    expect(find.text(NotificationsStrings.en.emptyTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notifications-mark-all-read')),
      findsNothing,
    );
  });

  testWidgets('unread only with nothing unread offers to show all', (
    tester,
  ) async {
    final repo = FakeNotificationRepository([
      notificationRow('a', isRead: true, title: 'Old news'),
    ]);
    await _pump(tester, repo);
    expect(find.text('Old news'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('notifications-unread-only')));
    await tester.pumpAndSettle();

    expect(repo.listCalls.last['unreadOnly'], isTrue);
    expect(find.text(NotificationsStrings.en.emptyUnreadTitle), findsOneWidget);
    await tester.tap(find.text(NotificationsStrings.en.showAll));
    await tester.pumpAndSettle();
    expect(find.text('Old news'), findsOneWidget);
  });

  testWidgets('scrolling to the end loads the next page', (tester) async {
    final rows = [
      for (var i = 0; i < 12; i++)
        notificationRow(
          'n$i',
          sentAt: '2026-12-05 ${(19 - i).toString().padLeft(2, '0')}:00:00',
          title: 'Row $i',
        ),
    ];
    final repo = FakeNotificationRepository(rows, pageSize: 5);
    await _pump(tester, repo, size: const Size(400, 600));

    await tester.dragUntilVisible(
      find.text('Row 11'),
      find.byKey(const ValueKey('notifications-list')),
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    expect(find.text('Row 11'), findsOneWidget);
    expect(repo.listCalls.length, greaterThanOrEqualTo(3));
    expect(repo.listCalls[1]['before'], repo.rows[4].cursor);
  });

  testWidgets('Arabic: right-to-left, Arabic day headers', (tester) async {
    await _pump(
      tester,
      FakeNotificationRepository(_mixedDays()),
      locale: const Locale('ar'),
    );
    expect(find.text('الإشعارات'), findsOneWidget);
    expect(find.text('اليوم'), findsOneWidget);
    expect(find.text('أمس'), findsOneWidget);
    final direction = Directionality.of(tester.element(find.text('اليوم')));
    expect(direction, TextDirection.rtl);
    expect(tester.takeException(), isNull);
  });

  group('NotificationBell', () {
    Widget bar() => Scaffold(
      appBar: AppBar(actions: const [NotificationBell()]),
      body: const SizedBox(),
    );

    testWidgets('shows the unread count and opens the page', (tester) async {
      final repo = FakeNotificationRepository(_mixedDays());
      await _pump(tester, repo, home: bar());

      expect(find.byKey(const ValueKey('notification-bell')), findsOneWidget);
      expect(find.text('1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('notification-bell')));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationsScreen), findsOneWidget);

      // Read everything, come back: the bell re-reads its count.
      await tester.tap(
        find.byKey(const ValueKey('notifications-mark-all-read')),
      );
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(NotificationsScreen), findsNothing);
      expect(find.text('1'), findsNothing);
    });

    testWidgets('an older server without the endpoint shows no bell', (
      tester,
    ) async {
      final repo = FakeNotificationRepository(_mixedDays())..unavailable = true;
      await _pump(tester, repo, home: bar());
      expect(find.byKey(const ValueKey('notification-bell')), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
