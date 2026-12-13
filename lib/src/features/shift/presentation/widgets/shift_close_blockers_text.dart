import 'package:flutter/widgets.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../models/shift_models.dart';

/// Localized title of one close-blocker category, shared by the End Shift
/// screen and the manager's force-close dialog.
String shiftCloseBlockerTitle(BuildContext context, String key) {
  final l10n = context.l10n;
  switch (key) {
    case ShiftCloseBlockerCategory.negativeStock:
      return l10n.shiftCloseBlockerNegativeStock;
    case ShiftCloseBlockerCategory.stockMovements:
      return l10n.shiftCloseBlockerStockMovements;
    case ShiftCloseBlockerCategory.drawerExpenses:
      return l10n.shiftCloseBlockerDrawerExpenses;
    case ShiftCloseBlockerCategory.paymentReceipts:
      return l10n.shiftCloseBlockerPaymentReceipts;
    case ShiftCloseBlockerCategory.onlinePayments:
      return l10n.shiftCloseBlockerOnlinePayments;
    case ShiftCloseBlockerCategory.undeliveredOrders:
      return Localizations.localeOf(context).languageCode == 'ar'
          ? 'طلبات لم تُسلَّم'
          : 'Undelivered orders';
    default:
      return key;
  }
}

/// "label · detail · 3h ago" for one open item.
String shiftCloseBlockerItemLine(
  BuildContext context,
  ShiftCloseBlockerItem item, {
  DateTime? now,
}) {
  final parts = <String>[
    if (item.label.trim().isNotEmpty) item.label.trim() else item.ref,
    if (item.detail.trim().isNotEmpty) item.detail.trim(),
  ];
  final age = shiftCloseBlockerAge(context, item.since, now: now);
  if (age != null) parts.add(age);
  return parts.join(' · ');
}

/// How long an item has been open, or null when the server sent no `since`.
String? shiftCloseBlockerAge(
  BuildContext context,
  DateTime? since, {
  DateTime? now,
}) {
  if (since == null) return null;
  final l10n = context.l10n;
  var age = (now ?? DateTime.now()).difference(since);
  if (age.isNegative) age = Duration.zero;
  if (age.inMinutes < 60) return l10n.shiftCloseBlockerAgeMinutes(age.inMinutes);
  if (age.inHours < 48) return l10n.shiftCloseBlockerAgeHours(age.inHours);
  return l10n.shiftCloseBlockerAgeDays(age.inDays);
}
