import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/constants/app_routes.dart';
import 'package:jarz_pos/src/features/pos/order_alert/push_tap_route.dart';

/// The one table both the Android tray and the Notifications page route by.
/// Every case here is what `OrderAlertBridge` did before it was extracted.
void main() {
  test('expense approval opens expenses', () {
    expect(
      pushTapRoute({'type': 'expense_approval_required'}),
      AppRoutes.expenses,
    );
  });

  test('label stock alert opens labels', () {
    expect(pushTapRoute({'type': 'label_stock_alert'}), AppRoutes.labels);
  });

  test(
    'branch count approval opens that count, rejection the count screen',
    () {
      expect(
        pushTapRoute({'type': 'branch_count_approval', 'count_name': 'WC-1'}),
        AppRoutes.weeklyCountDetailFor('WC-1'),
      );
      expect(
        pushTapRoute({'type': 'branch_count_approval'}),
        AppRoutes.weeklyCount,
      );
      expect(
        pushTapRoute({'type': 'branch_count_rejected', 'count_name': 'WC-1'}),
        AppRoutes.weeklyCount,
      );
    },
  );

  test('task opens the task, or the board without an id', () {
    expect(
      pushTapRoute({'type': 'task_notification', 'task_id': ' T-1 '}),
      AppRoutes.taskDetailFor('T-1'),
    );
    expect(pushTapRoute({'type': 'task_notification'}), AppRoutes.tasks);
  });

  test('checklist: a problem opens compliance, a reminder the list', () {
    expect(
      pushTapRoute({'type': 'checklist_notification', 'event': 'missed'}),
      AppRoutes.checklistCompliance,
    );
    expect(
      pushTapRoute({'type': 'checklist_notification', 'event': 'due_soon'}),
      AppRoutes.checklist,
    );
  });

  test('follow-ups, courier alerts and handovers open their lists', () {
    expect(pushTapRoute({'type': 'followup_daily'}), AppRoutes.followups);
    expect(pushTapRoute({'type': 'courier_alert'}), AppRoutes.courierAlerts);
    expect(
      pushTapRoute({'type': 'stock_handover'}),
      AppRoutes.stockTransferHandovers,
    );
  });

  test('settlement reminder opens the account, or Collections', () {
    expect(
      pushTapRoute({'type': 'settlement_reminder', 'customer': 'Shop A'}),
      AppRoutes.creditAccountDetailFor('Shop A'),
    );
    expect(
      pushTapRoute({'type': 'settlement_reminder'}),
      AppRoutes.creditCollections,
    );
  });

  test('chat opens the carried thread route, else the inbox', () {
    final thread = AppRoutes.chatThreadFor('CONV-1');
    expect(pushTapRoute({'type': 'chat_waiting', 'route': thread}), thread);
    expect(
      pushTapRoute({'type': 'chat_waiting', 'route': '/elsewhere'}),
      AppRoutes.chats,
    );
  });

  test('order alarm pushes and unknown types do not navigate', () {
    expect(pushTapRoute({'type': 'new_invoice', 'invoice_id': 'X'}), isNull);
    expect(pushTapRoute({'type': 'invoice_accepted'}), isNull);
    expect(pushTapRoute({'type': 'shift_started'}), isNull);
    expect(pushTapRoute({}), isNull);
  });
}
