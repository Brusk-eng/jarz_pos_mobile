import 'package:flutter/widgets.dart';

/// English and Arabic for the Notifications page and bell, picked by the
/// app's locale.
///
/// Feature-local rather than in the `.arb` files: an `.arb` edit forces a
/// full APK, and this feature ships as a Shorebird patch.
class NotificationsStrings {
  const NotificationsStrings._(this.isAr);

  static const en = NotificationsStrings._(false);
  static const ar = NotificationsStrings._(true);

  static NotificationsStrings of(BuildContext context) =>
      Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

  final bool isAr;

  String _t(String english, String arabic) => isAr ? arabic : english;

  String get title => _t('Notifications', 'الإشعارات');
  String get bellTooltip => _t('Notifications', 'الإشعارات');
  String bellTooltipUnread(int count) =>
      _t('Notifications ($count unread)', 'الإشعارات ($count غير مقروء)');
  String get unreadOnly => _t('Unread only', 'غير المقروء فقط');
  String get markAllRead => _t('Mark all read', 'تحديد الكل كمقروء');
  String get markAllReadFailed => _t(
    "Couldn't mark them read. Try again.",
    'تعذر التحديد كمقروء. حاول مرة أخرى.',
  );
  String get today => _t('Today', 'اليوم');
  String get yesterday => _t('Yesterday', 'أمس');
  String get earlier => _t('Earlier', 'أقدم');
  String get emptyTitle => _t('No notifications yet', 'لا توجد إشعارات بعد');
  String get emptyBody => _t(
    'Every notification sent to you appears here for 90 days.',
    'كل إشعار يصلك يظهر هنا لمدة ٩٠ يومًا.',
  );
  String get emptyUnreadTitle =>
      _t('No unread notifications', 'لا توجد إشعارات غير مقروءة');
  String get showAll => _t('Show all', 'عرض الكل');
  String get loadFailed =>
      _t("Couldn't load notifications", 'تعذر تحميل الإشعارات');
  String get loadMoreFailed => _t("Couldn't load more", 'تعذر تحميل المزيد');
  String get retry => _t('Retry', 'إعادة المحاولة');
  String get unavailable => _t(
    'Notification history is not available on this server yet.',
    'سجل الإشعارات غير متاح على هذا الخادم بعد.',
  );
  String get unreadLabel => _t('Unread', 'غير مقروء');
  String get untitled => _t('Notification', 'إشعار');
  String get allCategories => _t('All', 'الكل');
  String get emptyCategoryTitle =>
      _t('Nothing here yet', 'لا توجد إشعارات هنا بعد');
  String categoryUnreadTooltip(String label, int count) =>
      _t('$label: $count unread', '$label: $count غير مقروء');

  /// A category chip's label; an unknown key reads as Other.
  String category(String key) => switch (key) {
    'orders' => _t('Orders', 'الطلبات'),
    'stock' => _t('Stock', 'المخزون'),
    'approvals' => _t('Approvals', 'الموافقات'),
    'shift' => _t('Shifts', 'الورديات'),
    'tasks' => _t('Tasks', 'المهام'),
    'chat' => _t('Chats', 'المحادثات'),
    _ => _t('Other', 'أخرى'),
  };
}
