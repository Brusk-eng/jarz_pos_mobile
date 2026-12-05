import '../../../core/constants/app_routes.dart';
import '../../checklists/state/checklist_providers.dart';

/// Where a tap on a push lands, read from the push's data payload, or null
/// when that push has no screen of its own.
///
/// One table for every way a push can be opened: the Android tray (live app
/// or cold start, via `OrderAlertBridge`) and a row on the Notifications page.
/// Adding a push type here makes both of them open it the same way.
///
/// `new_invoice` / `invoice_accepted` deliberately return null: a tray tap on
/// those drives the order alarm (accept / stop ringing), not a navigation.
String? pushTapRoute(Map<String, dynamic> data) {
  String read(String key) => (data[key] ?? '').toString().trim();

  switch (read('type')) {
    case 'expense_approval_required':
      return AppRoutes.expenses;
    case 'label_stock_alert':
      return AppRoutes.labels;
    case 'branch_count_approval':
      // That count's review; without a name, the count screen.
      final name = read('count_name');
      return name.isEmpty
          ? AppRoutes.weeklyCount
          : AppRoutes.weeklyCountDetailFor(name);
    case 'branch_count_rejected':
      // The count screen, where the rejected branch offers the recount.
      return AppRoutes.weeklyCount;
    case 'task_notification':
      final id = read('task_id');
      return id.isEmpty ? AppRoutes.tasks : AppRoutes.taskDetailFor(id);
    case 'checklist_notification':
      return checklistRouteForPush(data);
    case 'followup_daily':
      return AppRoutes.followups;
    case 'settlement_reminder':
      // The shop's credit account; without a customer, the Collections list.
      final customer = read('customer');
      return customer.isEmpty
          ? AppRoutes.creditCollections
          : AppRoutes.creditAccountDetailFor(customer);
    case 'courier_alert':
      return AppRoutes.courierAlerts;
    case 'chat_waiting':
      // The push carries the thread's route; anything else lands on the inbox.
      final route = read('route');
      return route.startsWith(AppRoutes.chats) ? route : AppRoutes.chats;
    case 'stock_handover':
      return AppRoutes.stockTransferHandovers;
  }
  return null;
}
