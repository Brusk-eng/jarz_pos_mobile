import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/order_calls/call_log_service.dart';
import 'package:jarz_pos/src/features/order_calls/order_call_models.dart';
import 'package:jarz_pos/src/features/order_calls/order_call_repository.dart';
import 'package:jarz_pos/src/features/order_calls/order_call_store.dart';
import 'package:jarz_pos/src/features/order_calls/order_call_tracker.dart';

class FakeCallLog implements CallLogService {
  FakeCallLog({this.perm = CallLogPermission.granted, this.calls = const [], this.grantOnRequest = true});
  CallLogPermission perm;
  List<DeviceCall> calls;
  bool grantOnRequest;
  int requests = 0;
  int? lastSince;

  @override
  bool get supported => perm != CallLogPermission.unsupported;
  @override
  Future<CallLogPermission> status() async => perm;
  @override
  Future<bool> request() async {
    requests++;
    if (grantOnRequest) perm = CallLogPermission.granted;
    return grantOnRequest;
  }

  @override
  Future<bool> openSettings() async => true;

  @override
  Future<List<DeviceCall>> query(int sinceMillis) async {
    lastSince ??= sinceMillis; // the sync's own read; later reads are heartbeats
    return calls;
  }
}

class FakeRepo implements OrderCallRepository {
  final List<List<Map<String, dynamic>>> batches = [];
  bool fail = false;

  @override
  Future<LogCallsResult> logCalls(List<Map<String, dynamic>> calls) async {
    if (fail) throw Exception('offline');
    batches.add(calls);
    final invs = <String, OrderCallStatus>{
      for (final c in calls)
        if (c['invoice'] != null)
          c['invoice'] as String: const OrderCallStatus(
            callCount: 1, answeredCallCount: 1, lastCallAnswered: true),
    };
    return LogCallsResult(logged: calls.length, invoices: invs);
  }

  final List<Map<String, dynamic>> heartbeats = [];

  @override
  Future<void> reportCallDevice(Map<String, dynamic> report) async {
    if (fail) throw Exception('offline');
    heartbeats.add(report);
  }

  @override
  Future<CallDevices?> getCallDevices() async => null;

  @override
  Future<DeviceCalls> getDeviceCalls(
          {required String fromDate,
          required String toDate,
          String? posProfile,
          bool onlyUnmatched = false}) async =>
      const DeviceCalls();

  @override
  Future<List<OrderCallEntry>> getOrderCalls(String invoice) async => const [];
  @override
  Future<CallCompliance> getCompliance(
          {required String fromDate, required String toDate, String? posProfile}) async =>
      CallCompliance(fromDate: fromDate, toDate: toDate);
}

class FakeStore implements OrderCallStore {
  int? last;
  bool asked = false;
  @override
  Future<int?> lastSyncMs() async => last;
  @override
  Future<void> setLastSyncMs(int ms) async => last = ms;
  @override
  Future<String> deviceId() async => 'dev-1';
  @override
  Future<bool> permissionAsked() async => asked;
  @override
  Future<void> setPermissionAsked() async => asked = true;
}

DeviceCall call(String id, String number, DeviceCallType t, {int date = 1000, int dur = 30}) =>
    DeviceCall(id: id, number: number, dateMs: date, durationSeconds: dur, type: t);

void main() {
  const now = 100 * 60 * 60 * 1000;

  group('buildPayload', () {
    test('maps directions, matches by phone, sends unmatched once with invoice null', () {
      final out = OrderCallTracker.buildPayload(
        calls: [
          call('1', '+201012345678', DeviceCallType.outgoing),
          call('2', '01012345678', DeviceCallType.missed),
          call('3', '01099999999', DeviceCallType.outgoing),
          call('4', '01012345678', DeviceCallType.other),
        ],
        openOrders: const [OpenOrderPhone('SINV-1', '010 1234 5678')],
        pendingDials: const [],
        deviceId: 'dev-1',
        posProfile: 'Maadi',
      );
      expect(out.length, 3);
      expect(out[2]['invoice'], isNull);
      expect(out[2]['phone'], '01099999999');
      expect(out.every((r) => r['pos_profile'] == 'Maadi'), isTrue);
      expect(out[0], {
        'invoice': 'SINV-1',
        'phone': '+201012345678',
        'direction': 'Outgoing',
        'started_at': 1000,
        'duration_seconds': 30,
        'device_call_id': '1',
        'device_id': 'dev-1',
        'source': 'Call Log',
        'pos_profile': 'Maadi',
      });
      expect(out[1]['direction'], 'Incoming');
    });

    test('rows with an empty number are skipped; no profile hint gives null', () {
      final out = OrderCallTracker.buildPayload(
        calls: [
          call('1', '', DeviceCallType.incoming),
          call('2', '01099999999', DeviceCallType.rejected),
        ],
        openOrders: const [],
        pendingDials: const [],
        deviceId: 'd',
      );
      expect(out.length, 1);
      expect(out.single['direction'], 'Incoming');
      expect(out.single['pos_profile'], isNull);
    });

    test('a pending dial matches even when the order is not open; no duplicate rows', () {
      final out = OrderCallTracker.buildPayload(
        calls: [call('1', '01012345678', DeviceCallType.outgoing)],
        openOrders: const [OpenOrderPhone('SINV-1', '01012345678')],
        pendingDials: const [
          OpenOrderPhone('SINV-1', '01012345678'),
          OpenOrderPhone('SINV-9', '01012345678'),
        ],
        deviceId: 'd',
      );
      expect(out.map((e) => e['invoice']).toSet(), {'SINV-1', 'SINV-9'});
      expect(out.length, 2);
    });
  });

  group('sync', () {
    test('uploads matches, updates status, advances lastSync, batches at 200', () async {
      final log = FakeCallLog(calls: [
        for (var i = 0; i < 450; i++)
          call('$i', '01012345678', DeviceCallType.outgoing, date: 1000 + i),
      ]);
      final repo = FakeRepo();
      final store = FakeStore();
      final t = OrderCallTracker(callLog: log, repository: repo, store: store, nowMs: () => now);
      await t.sync(const [OpenOrderPhone('SINV-1', '01012345678')]);
      expect(repo.batches.map((b) => b.length), [200, 200, 50]);
      expect(t.state['SINV-1']?.answeredCallCount, 1);
      expect(store.last, now);
      // 48h lookback on first run
      expect(OrderCallTracker.maxLookbackMs, 48 * 60 * 60 * 1000);
      expect(log.lastSince, now - OrderCallTracker.maxLookbackMs);
    });

    test('window overlaps lastSync by 2 minutes, floored at 48h', () async {
      final log = FakeCallLog();
      final store = FakeStore()..last = now - 60 * 1000;
      final t = OrderCallTracker(callLog: log, repository: FakeRepo(), store: store, nowMs: () => now);
      await t.sync(const []);
      expect(log.lastSince, now - 60 * 1000 - OrderCallTracker.overlapMs);
      store.last = now - 60 * 60 * 60 * 1000;
      log.lastSince = null;
      await t.sync(const []);
      expect(log.lastSince, now - OrderCallTracker.maxLookbackMs);
    });

    test('failure is silent and does not advance lastSync', () async {
      final repo = FakeRepo()..fail = true;
      final store = FakeStore();
      final t = OrderCallTracker(
        callLog: FakeCallLog(calls: [call('1', '01012345678', DeviceCallType.outgoing)]),
        repository: repo,
        store: store,
        nowMs: () => now,
      );
      await t.sync(const [OpenOrderPhone('SINV-1', '01012345678')]);
      expect(store.last, isNull);
    });

    test('does nothing without permission', () async {
      final log = FakeCallLog(perm: CallLogPermission.denied);
      final repo = FakeRepo();
      final t = OrderCallTracker(callLog: log, repository: repo, store: FakeStore(), nowMs: () => now);
      await t.sync(const [OpenOrderPhone('SINV-1', '01012345678')]);
      expect(repo.batches, isEmpty);
      expect(log.lastSince, isNull);
    });
  });

  group('heartbeat', () {
    test('reports permission, tracking, counts and profile; throttled to 5 min', () async {
      var t = now;
      final repo = FakeRepo();
      final tracker = OrderCallTracker(
        callLog: FakeCallLog(calls: [
          call('1', '01012345678', DeviceCallType.outgoing, date: now - 5000),
          call('2', '01099999999', DeviceCallType.incoming, date: now - 9000),
        ]),
        repository: repo,
        store: FakeStore(),
        nowMs: () => t,
      );
      await tracker.sync(const [], posProfile: 'Maadi');
      expect(repo.heartbeats.length, 1);
      final h = repo.heartbeats.single;
      expect(h['device_id'], 'dev-1');
      expect(h['permission'], 'granted');
      expect(h['tracking'], 1);
      expect(h['pos_profile'], 'Maadi');
      expect(h['last_call_ms'], now - 5000);
      expect(h['calls_seen_48h'], 2);
      expect(h['last_sync_ms'], now);
      expect(h['platform'], isNotEmpty);
      t += 60 * 1000;
      await tracker.sync(const []);
      expect(repo.heartbeats.length, 1, reason: 'throttled');
      t += 5 * 60 * 1000;
      await tracker.sync(const []);
      expect(repo.heartbeats.length, 2);
    });

    test('a permission change reports at once, with tracking 0', () async {
      final log = FakeCallLog();
      final repo = FakeRepo();
      final tracker = OrderCallTracker(
          callLog: log, repository: repo, store: FakeStore(), nowMs: () => now);
      await tracker.sync(const []);
      log.perm = CallLogPermission.permanentlyDenied;
      await tracker.sync(const []);
      expect(repo.heartbeats.length, 2);
      expect(repo.heartbeats.last['permission'], 'permanently_denied');
      expect(repo.heartbeats.last['tracking'], 0);
    });

    test('a manager phone reports not tracked and never reads the log', () async {
      final log = FakeCallLog();
      final repo = FakeRepo();
      final tracker = OrderCallTracker(
          callLog: log, repository: repo, store: FakeStore(), nowMs: () => now);
      await tracker.reportNotTracked(posProfile: 'Maadi');
      expect(repo.heartbeats.single['tracking'], 0);
      expect(repo.heartbeats.single['permission'], 'unsupported');
      expect(log.lastSince, isNull);
    });

    test('a failing heartbeat is silent', () async {
      final repo = FakeRepo()..fail = true;
      final tracker = OrderCallTracker(
          callLog: FakeCallLog(perm: CallLogPermission.denied),
          repository: repo,
          store: FakeStore(),
          nowMs: () => now);
      await tracker.sync(const []);
    });
  });

  group('dial', () {
    test('asks once with explanation, then launches', () async {
      final log = FakeCallLog(perm: CallLogPermission.denied);
      final store = FakeStore();
      final launched = <String>[];
      var explained = 0;
      final t = OrderCallTracker(
        callLog: log,
        repository: FakeRepo(),
        store: store,
        launcher: (p) async { launched.add(p); return true; },
        nowMs: () => now,
      );
      final ok = await t.dial(
          invoice: 'SINV-1', phone: '01012345678', explain: () async { explained++; return true; });
      expect(ok, isTrue);
      expect(explained, 1);
      expect(log.requests, 1);
      expect(launched, ['01012345678']);
      // second dial: already asked
      log.perm = CallLogPermission.denied;
      await t.dial(invoice: 'SINV-1', phone: '01012345678', explain: () async { explained++; return true; });
      expect(explained, 1);
      expect(log.requests, 1);
    });

    test('denied permission posts a Tap Only row', () async {
      final repo = FakeRepo();
      final store = FakeStore()..asked = true;
      final t = OrderCallTracker(
        callLog: FakeCallLog(perm: CallLogPermission.permanentlyDenied),
        repository: repo,
        store: store,
        launcher: (_) async => true,
        nowMs: () => now,
      );
      await t.dial(invoice: 'SINV-1', phone: '01012345678');
      expect(repo.batches.single.single, containsPair('source', 'Tap Only'));
      expect(repo.batches.single.single['started_at'], now);
      expect(repo.batches.single.single['duration_seconds'], isNull);
      expect(repo.batches.single.single['direction'], 'Outgoing');
    });

    test('a failing upload never blocks dialing', () async {
      final repo = FakeRepo()..fail = true;
      final t = OrderCallTracker(
        callLog: FakeCallLog(perm: CallLogPermission.unsupported),
        repository: repo,
        store: FakeStore()..asked = true,
        launcher: (_) async => true,
      );
      expect(await t.dial(invoice: 'SINV-1', phone: '01012345678'), isTrue);
    });

    test('granted permission remembers the dial so an off-board order still matches', () async {
      final log = FakeCallLog(calls: [call('7', '+201012345678', DeviceCallType.outgoing)]);
      final repo = FakeRepo();
      final t = OrderCallTracker(
        callLog: log,
        repository: repo,
        store: FakeStore(),
        launcher: (_) async => true,
        nowMs: () => now,
      );
      await t.dial(invoice: 'SINV-5', phone: '01012345678');
      expect(repo.batches, isEmpty);
      await t.sync(const []);
      expect(repo.batches.single.single['invoice'], 'SINV-5');
    });
  });
}
