import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/order_calls/order_call_models.dart';
import 'package:jarz_pos/src/features/order_calls/order_call_tracker.dart';
import 'package:jarz_pos/src/features/order_calls/presentation/all_calls_tab.dart' show deviceStatusStyle;
import 'package:jarz_pos/src/features/order_calls/presentation/order_call_background.dart';
import 'package:jarz_pos/src/features/order_calls/presentation/call_checks_screen.dart';
import 'order_call_tracker_test.dart' show FakeCallLog, FakeRepo, FakeStore;
import 'package:jarz_pos/src/features/order_calls/presentation/order_call_chip.dart';

Widget host(Widget w, {Locale locale = const Locale('en')}) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('ar')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: Center(child: w)),
    );

void main() {
  testWidgets('answered shows Called hh:mm', (t) async {
    await t.pumpWidget(host(OrderCallChip(
      state: 'In Progress',
      status: OrderCallStatus(
          callCount: 2,
          answeredCallCount: 1,
          lastCallAt: DateTime(2026, 12, 4, 9, 5),
          lastCallAnswered: true),
    )));
    expect(find.text('Called 09:05'), findsOneWidget);
  });

  testWidgets('calls but none answered shows No answer xN', (t) async {
    await t.pumpWidget(host(const OrderCallChip(
      state: 'Received',
      status: OrderCallStatus(callCount: 2),
    )));
    expect(find.text('No answer ×2'), findsOneWidget);
  });

  testWidgets('no calls in Received/Recieved/In Progress is the red Not called', (t) async {
    for (final s in ['Received', 'Recieved', 'In Progress']) {
      await t.pumpWidget(host(OrderCallChip(state: s, status: OrderCallStatus.none)));
      expect(find.text('Not called'), findsOneWidget, reason: s);
      expect(chipKindFor(s, OrderCallStatus.none), OrderCallChipKind.notCalledUrgent);
    }
  });

  testWidgets('no calls once out for delivery is the muted Not called', (t) async {
    await t.pumpWidget(host(OrderCallChip(state: 'Out for Delivery', status: OrderCallStatus.none)));
    expect(find.text('Not called'), findsOneWidget);
    expect(chipKindFor('Out For Delivery', OrderCallStatus.none), OrderCallChipKind.notCalledMuted);
    expect(chipKindFor('Delivered', OrderCallStatus.none), OrderCallChipKind.notCalledMuted);
  });

  testWidgets('other states show nothing', (t) async {
    await t.pumpWidget(host(OrderCallChip(state: 'Cancelled', status: OrderCallStatus.none)));
    expect(find.text('Not called'), findsNothing);
  });

  testWidgets('Arabic labels', (t) async {
    await t.pumpWidget(host(
      const OrderCallChip(state: 'Received', status: OrderCallStatus(callCount: 3)),
      locale: const Locale('ar'),
    ));
    expect(find.text('لم يرد ×3'), findsOneWidget);
  });

  testWidgets('tap fires callback', (t) async {
    var taps = 0;
    await t.pumpWidget(host(OrderCallChip(
        state: 'Received', status: OrderCallStatus.none, onTap: () => taps++)));
    await t.tap(find.text('Not called'));
    expect(taps, 1);
  });

  for (final allowed in [true, false]) {
    testWidgets('badge visible only for the manager tier (allowed=$allowed)', (t) async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          canViewCallChecksProvider.overrideWithValue(allowed),
          orderCallTrackerProvider.overrideWith((ref) => OrderCallTracker(
                callLog: FakeCallLog(),
                repository: FakeRepo(),
                store: FakeStore(),
              )),
        ],
        child: host(const OrderCallBadge(
          invoice: 'SINV-1',
          state: 'Received',
          baseStatus: OrderCallStatus.none,
        )),
      ));
      expect(find.text('Not called'), allowed ? findsOneWidget : findsNothing);
    });
  }

  test('device calls parse', () {
    final d = DeviceCalls.fromJson({
      'calls': [
        {
          'call_uid': 'u1',
          'started_at': '2026-12-04T09:30:00',
          'phone': '01012345678',
          'direction': 'Incoming',
          'duration_seconds': 75,
          'answered': true,
          'source': 'Call Log',
          'logged_by': 'a@b.c',
          'logged_by_name': 'Ali',
          'pos_profile': 'Maadi',
          'invoices': ['SINV-1'],
          'customer_name': 'Sara',
        },
        {'call_uid': 'u2', 'phone': '01099999999', 'direction': 'Outgoing'},
      ],
      'totals': {'calls': 2, 'outgoing': 1, 'incoming': 1, 'answered': 1, 'unmatched': 1, 'talk_seconds': 75},
      'by_user': [
        {'user': 'a@b.c', 'full_name': 'Ali', 'calls': 2, 'outgoing': 1, 'incoming': 1, 'answered': 1, 'talk_seconds': 75, 'unmatched': 1},
      ],
    });
    expect(d.calls.length, 2);
    expect(d.calls[0].invoices, ['SINV-1']);
    expect(d.calls[0].durationSeconds, 75);
    expect(d.calls[1].invoices, isEmpty);
    expect(d.calls[1].startedAt, isNull);
    expect(d.totals.unmatched, 1);
    expect(d.totals.talkSeconds, 75);
    expect(d.byUser.single.totals.calls, 2);
    expect(DeviceCalls.fromJson(const {}).calls, isEmpty);
  });

  test('call devices parse; silent logins accept list or text branches', () {
    final d = CallDevices.fromJson({
      'devices': [
        {
          'device_id': 'abc',
          'user': 'a@b.c',
          'full_name': 'Ali',
          'pos_profile': 'Maadi',
          'permission': 'granted',
          'tracking': 1,
          'last_seen': '2026-12-04T09:30:00',
          'calls_seen_48h': 12,
          'uploads_48h': 10,
          'status': 'ok',
        },
      ],
      'silent_logins': [
        {'user': 'x@y.z', 'full_name': 'Sara', 'branches': ['A', 'B'], 'last_active': '2026-12-03T10:00:00'},
        {'user': 'q', 'branches': 'C'},
      ],
    });
    expect(d.devices.single.tracking, isTrue);
    expect(d.devices.single.status, 'ok');
    expect(d.devices.single.callsSeen48h, 12);
    expect(d.silentLogins[0].branches, 'A, B');
    expect(d.silentLogins[1].branches, 'C');
    expect(CallDevices.fromJson(const {}).devices, isEmpty);
    expect(deviceStatusStyle('permission_off').color, Colors.red);
    expect(deviceStatusStyle('ok').en, 'Sending');
  });

  test('background start is idempotent (one timer for the session)', () {
    final c = ProviderContainer(overrides: [
      orderCallTrackerProvider.overrideWith((ref) => OrderCallTracker(
            callLog: FakeCallLog(), repository: FakeRepo(), store: FakeStore())),
    ]);
    addTearDown(c.dispose);
    TestWidgetsFlutterBinding.ensureInitialized();
    final bg = c.read(orderCallBackgroundProvider);
    expect(bg.started, isFalse);
    bg.start();
    bg.start();
    expect(identical(c.read(orderCallBackgroundProvider), bg), isTrue);
    expect(bg.started, isTrue);
    bg.stop();
    expect(bg.started, isFalse);
  });
}
