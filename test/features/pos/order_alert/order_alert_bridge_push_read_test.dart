import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/router.dart' show currentAuthStateProvider;
import 'package:jarz_pos/src/features/notifications/data/notification_history_repository.dart';
import 'package:jarz_pos/src/features/pos/data/repositories/pos_repository.dart';
import 'package:jarz_pos/src/features/pos/order_alert/data/order_alert_service.dart';
import 'package:jarz_pos/src/features/pos/order_alert/domain/invoice_alert.dart';
import 'package:jarz_pos/src/features/pos/order_alert/order_alert_bridge.dart';
import 'package:jarz_pos/src/features/pos/order_alert/state/order_alert_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../notifications/notification_fakes.dart';

class _NoService implements OrderAlertService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoPosRepository implements PosRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records what the bridge asks of the order alarm, and does nothing else.
class _FakeOrderAlertController extends OrderAlertController {
  _FakeOrderAlertController() : super(_NoService(), _NoPosRepository());

  final List<String> calls = [];

  @override
  Future<void> syncPendingAlerts() async => calls.add('sync');

  @override
  Future<void> handleInvoiceAccepted(String invoiceId) async =>
      calls.add('accepted:$invoiceId');

  @override
  Future<void> enqueueAlert(
    InvoiceAlert alert, {
    bool fromNotification = false,
    bool triggerNativeEffects = true,
  }) async => calls.add('enqueue:${alert.invoiceId}');
}

final _bridgeProvider = Provider<OrderAlertBridge>(
  (ref) => OrderAlertBridge.forTesting(ref),
);

class _Harness {
  _Harness(this.repo, this.controller, this.container);

  final FakeNotificationRepository repo;
  final _FakeOrderAlertController controller;
  final ProviderContainer container;

  OrderAlertBridge get bridge => container.read(_bridgeProvider);
}

_Harness _harness({bool missing = false}) {
  final repo = FakeNotificationRepository([
    notificationRow('row-1', type: 'new_invoice', historyKey: 'ACC-SINV-1'),
  ])..markPushReadMissing = missing;
  final controller = _FakeOrderAlertController();
  final container = ProviderContainer(
    overrides: [
      notificationHistoryRepositoryProvider.overrideWithValue(repo),
      currentAuthStateProvider.overrideWith((ref) => true),
      orderAlertControllerProvider.overrideWith((ref) => controller),
    ],
  );
  addTearDown(container.dispose);
  return _Harness(repo, controller, container);
}

/// Lets fire-and-forget futures and the bridge's delayed syncs run out.
Future<void> _drain(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('tray tap marks the history row read', () {
    testWidgets('live tap on a new order (alarm push) sends history_key', (
      tester,
    ) async {
      final h = _harness();
      h.bridge.debugHandleRemoteMessage(
        const RemoteMessage(
          data: {
            'type': 'new_invoice',
            'invoice_id': 'ACC-SINV-1',
            'history_key': 'ACC-SINV-1',
          },
        ),
        openedApp: true,
      );
      await _drain(tester);

      expect(h.repo.markPushReadCalls, hasLength(1));
      final call = h.repo.markPushReadCalls.single;
      expect(call['history_key'], 'ACC-SINV-1');
      expect((call['data'] as Map)['invoice_id'], 'ACC-SINV-1');
      expect(h.repo.rows.single.isRead, isTrue);
      // The order alarm path ran as before.
      expect(h.controller.calls, contains('sync'));
    });

    testWidgets('a foreground push that was not tapped is not marked', (
      tester,
    ) async {
      final h = _harness();
      h.bridge.debugHandleRemoteMessage(
        const RemoteMessage(
          data: {'type': 'task_notification', 'history_key': 'k1'},
        ),
      );
      await _drain(tester);
      expect(h.repo.markPushReadCalls, isEmpty);
    });

    testWidgets('cold-start launch payload: every type, incl. the alarm ones', (
      tester,
    ) async {
      final h = _harness();
      h.bridge.debugHandleLaunchPayload({
        'type': 'new_invoice',
        'invoice_id': 'ACC-SINV-1',
        'history_key': 'ACC-SINV-1',
        'google.message_id': '0:123',
      });
      h.bridge.debugHandleLaunchPayload({
        'type': 'invoice_accepted',
        'invoice_id': 'ACC-SINV-2',
        'history_key': 'invoice_accepted:ACC-SINV-2',
      });
      h.bridge.debugHandleLaunchPayload({
        'type': 'task_notification',
        'task_id': 'T-1',
        'history_key': 'task:T-1',
      });
      await _drain(tester);

      expect(h.repo.markPushReadCalls.map((c) => c['history_key']), [
        'ACC-SINV-1',
        'invoice_accepted:ACC-SINV-2',
        'task:T-1',
      ]);
      // Firebase's transport keys are not sent as payload.
      final firstData = h.repo.markPushReadCalls.first['data'] as Map;
      expect(firstData.containsKey('google.message_id'), isFalse);
      // The alarm handling itself is unchanged.
      expect(h.controller.calls, contains('accepted:ACC-SINV-2'));
    });

    testWidgets('a push sent before history keys: the data goes as fallback', (
      tester,
    ) async {
      final h = _harness();
      h.bridge.debugHandleLaunchPayload({
        'type': 'stock_handover',
        'notification_id': 'HO-1',
      });
      await _drain(tester);
      final call = h.repo.markPushReadCalls.single;
      expect(call['history_key'], isNull);
      expect(call['data'], {
        'type': 'stock_handover',
        'notification_id': 'HO-1',
      });
    });

    testWidgets('the same tap arriving twice is reported once', (tester) async {
      final h = _harness();
      const data = {'type': 'new_invoice', 'history_key': 'ACC-SINV-1'};
      h.bridge.debugHandleLaunchPayload(data);
      h.bridge.debugHandleRemoteMessage(
        const RemoteMessage(data: data),
        openedApp: true,
      );
      await _drain(tester);
      expect(h.repo.markPushReadCalls, hasLength(1));
    });

    testWidgets('web notification click marks the invoice push read', (
      tester,
    ) async {
      final h = _harness();
      h.bridge.debugHandleWebNotificationClick('ACC-SINV-9');
      await _drain(tester);
      final data = h.repo.markPushReadCalls.single['data'] as Map;
      expect(data['notification_id'], 'ACC-SINV-9');
      expect(data['invoice_id'], 'ACC-SINV-9');
    });

    testWidgets('an older server without mark_push_read: silently ignored', (
      tester,
    ) async {
      final h = _harness(missing: true);
      h.bridge.debugHandleLaunchPayload({
        'type': 'new_invoice',
        'history_key': 'ACC-SINV-1',
      });
      await _drain(tester);
      expect(h.repo.markPushReadCalls, hasLength(1));
      expect(h.repo.rows.single.isRead, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
