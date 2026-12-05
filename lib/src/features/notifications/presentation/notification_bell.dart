import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/notification_providers.dart';
import 'notifications_screen.dart';
import 'notifications_strings.dart';

/// Opens the Notifications page over the current screen and re-reads the
/// bell's count when it closes.
///
/// Pushed with the Navigator (not a GoRouter route) so the feature ships as
/// a Shorebird patch: a new route means editing `core/router.dart`, which
/// forces a full APK.
Future<void> openNotificationsScreen(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => const NotificationsScreen(),
      settings: const RouteSettings(name: 'notifications'),
    ),
  );
  // Returning from the page (Back, or after opening a row's screen).
  await container.read(notificationBadgeProvider.notifier).refresh();
}

/// The unread label: the count, capped at 99+.
String notificationBadgeLabel(int count) => count > 99 ? '99+' : '$count';

/// Bell with the unread badge, for an app bar. Renders nothing until the
/// server has answered that it keeps notification history, so an older
/// backend never shows a bell (or an error).
class NotificationBell extends ConsumerWidget {
  const NotificationBell({
    super.key,
    this.color,
    this.iconSize,
    this.compact = false,
  });

  /// Icon colour; defaults to the app bar's foreground.
  final Color? color;
  final double? iconSize;

  /// Compact density for crowded phone bars.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final badge = ref.watch(notificationBadgeProvider);
    if (!badge.showBell) return const SizedBox.shrink();
    final t = NotificationsStrings.of(context);
    final unread = badge.unread;
    return IconButton(
      key: const ValueKey('notification-bell'),
      tooltip: unread > 0 ? t.bellTooltipUnread(unread) : t.bellTooltip,
      visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
      iconSize: iconSize,
      onPressed: () => openNotificationsScreen(context),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(notificationBadgeLabel(unread)),
        child: Icon(
          unread > 0 ? Icons.notifications_active : Icons.notifications_none,
          color: color,
        ),
      ),
    );
  }
}
