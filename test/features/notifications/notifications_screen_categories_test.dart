import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/core/router.dart' show currentAuthStateProvider;
import 'package:jarz_pos/src/features/notifications/data/notification_history_repository.dart';
import 'package:jarz_pos/src/features/notifications/presentation/notifications_screen.dart';
import 'package:jarz_pos/src/features/notifications/presentation/notifications_strings.dart';
import 'package:jarz_pos/src/features/notifications/state/notification_providers.dart';

import 'notification_fakes.dart';

Future<void> _pump(
  WidgetTester tester,
  FakeNotificationRepository repo, {
  Locale locale = const Locale('en'),
  Size size = const Size(900, 1200),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        notificationHistoryRepositoryProvider.overrideWithValue(repo),
        currentAuthStateProvider.overrideWith((ref) => true),
        notificationsClockProvider.overrideWithValue(
          () => DateTime(2026, 12, 5, 20),
        ),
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
        home: const NotificationsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

List<Map<String, dynamic>> _rows() => [
  notificationRow(
    'o1',
    category: 'orders',
    type: 'new_invoice',
    title: 'New order',
  ),
  notificationRow(
    'o2',
    category: 'orders',
    type: 'new_invoice',
    isRead: true,
    title: 'Old order',
    sentAt: '2026-12-05 10:00:00',
  ),
  notificationRow(
    's1',
    category: 'stock',
    type: 'stock_handover',
    isRead: true,
    title: 'Handover waiting',
    sentAt: '2026-12-05 09:00:00',
  ),
  notificationRow(
    'x1',
    category: 'mystery',
    type: 'brand_new_type',
    title: 'Something new',
    sentAt: '2026-12-05 08:00:00',
  ),
];

Finder _chip(String key) => find.byKey(ValueKey('notifications-category-$key'));

void main() {
  testWidgets('chips: All plus one per category, with unread counts', (
    tester,
  ) async {
    await _pump(tester, FakeNotificationRepository(_rows()));

    expect(_chip('all'), findsOneWidget);
    expect(_chip('orders'), findsOneWidget);
    expect(_chip('stock'), findsOneWidget);
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Stock'), findsOneWidget);
    // Orders has one unread; Stock none.
    expect(
      find.descendant(of: _chip('orders'), matching: find.text('1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _chip('stock'), matching: find.text('1')),
      findsNothing,
    );
    expect(tester.widget<ChoiceChip>(_chip('all')).selected, isTrue);
  });

  testWidgets('tapping a chip filters, and combines with unread only', (
    tester,
  ) async {
    final repo = FakeNotificationRepository(_rows());
    await _pump(tester, repo);

    await tester.tap(_chip('orders'));
    await tester.pumpAndSettle();
    expect(repo.listCalls.last['category'], 'orders');
    expect(find.text('New order'), findsOneWidget);
    expect(find.text('Old order'), findsOneWidget);
    expect(find.text('Handover waiting'), findsNothing);
    expect(tester.widget<ChoiceChip>(_chip('orders')).selected, isTrue);

    await tester.tap(find.byKey(const ValueKey('notifications-unread-only')));
    await tester.pumpAndSettle();
    expect(repo.listCalls.last['category'], 'orders');
    expect(repo.listCalls.last['unreadOnly'], isTrue);
    expect(find.text('New order'), findsOneWidget);
    expect(find.text('Old order'), findsNothing);

    await tester.tap(_chip('all'));
    await tester.pumpAndSettle();
    expect(repo.listCalls.last['category'], isNull);
    expect(repo.listCalls.last['unreadOnly'], isTrue);
  });

  testWidgets('each row shows its category icon; unknown key -> Other', (
    tester,
  ) async {
    await _pump(tester, FakeNotificationRepository(_rows()));

    Finder iconIn(String row, IconData icon) => find.descendant(
      of: find.byKey(ValueKey('notification-row-$row')),
      matching: find.byIcon(icon),
    );
    expect(iconIn('o1', Icons.receipt_long_outlined), findsOneWidget);
    expect(iconIn('s1', Icons.inventory_2_outlined), findsOneWidget);
    expect(iconIn('x1', Icons.more_horiz), findsOneWidget);
    // An unknown key is labelled Other.
    expect(NotificationsStrings.en.category('mystery'), 'Other');
    expect(NotificationsStrings.ar.category('mystery'), 'أخرى');
  });

  testWidgets('an older server: no category chips, generic icon', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeNotificationRepository([
        notificationRow('a', title: 'Plain'),
      ], sendCategories: false),
    );
    expect(_chip('all'), findsNothing);
    expect(
      find.byKey(const ValueKey('notifications-unread-only')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('notification-row-a')),
        matching: find.byIcon(Icons.notifications_none),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Arabic chip labels', (tester) async {
    await _pump(
      tester,
      FakeNotificationRepository(_rows()),
      locale: const Locale('ar'),
    );
    expect(find.text('الكل'), findsOneWidget);
    expect(find.text('الطلبات'), findsOneWidget);
    expect(find.text('المخزون'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone width, Arabic: the chip row scrolls, nothing overflows', (
    tester,
  ) async {
    await _pump(
      tester,
      FakeNotificationRepository(_rows()),
      locale: const Locale('ar'),
      size: const Size(360, 800),
    );
    expect(tester.takeException(), isNull);
    await tester.drag(
      find.byKey(const ValueKey('notifications-filter-bar')),
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_chip('stock'), findsOneWidget);
  });
}
