import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/network/dio_provider.dart';
import 'call_log_service.dart';
import 'order_call_models.dart';
import 'order_call_repository.dart';
import 'order_call_store.dart';
import 'phone_match.dart';

/// An open Kanban order whose customer may be called.
class OpenOrderPhone {
  final String invoice;
  final String phone;
  const OpenOrderPhone(this.invoice, this.phone);
}

class _PendingDial {
  final String invoice;
  final String phone;
  final int dialedAtMs;
  const _PendingDial(this.invoice, this.phone, this.dialedAtMs);
}

/// Lets the UI explain why call-log access is wanted before the system dialog.
/// Returns true to go ahead and ask.
typedef PermissionExplainer = Future<bool> Function();
typedef PhoneLauncher = Future<bool> Function(String phone);

Future<bool> _defaultLauncher(String phone) async {
  final cleaned = phone.replaceAll(RegExp(r'[^\d+]'), '');
  final uri = Uri(scheme: 'tel', path: cleaned);
  try {
    return await launchUrl(uri);
  } catch (e) {
    debugPrint('order_calls: launch failed: $e');
    return false;
  }
}

/// Call status per invoice learned from this device's own uploads. The Kanban
/// card overlays it on the status that came with the board payload so a card
/// updates the moment a call is logged.
class OrderCallTracker extends StateNotifier<Map<String, OrderCallStatus>> {
  OrderCallTracker({
    required CallLogService callLog,
    required OrderCallRepository repository,
    required OrderCallStore store,
    PhoneLauncher? launcher,
    int Function()? nowMs,
  }) : _callLog = callLog,
       _repo = repository,
       _store = store,
       _launch = launcher ?? _defaultLauncher,
       _now = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       super(const {});

  static const int heartbeatIntervalMs = 5 * 60 * 1000;
  static const int overlapMs = 2 * 60 * 1000;
  static const int maxLookbackMs = 48 * 60 * 60 * 1000;

  final CallLogService _callLog;
  final OrderCallRepository _repo;
  final OrderCallStore _store;
  final PhoneLauncher _launch;
  final int Function() _now;

  final List<_PendingDial> _pending = [];
  bool _syncing = false;
  CallLogPermission? _lastReportedPerm;
  int _lastHeartbeatMs = 0;
  String? _posProfileHint;

  /// Asks for call-log access when it is neither granted nor asked before.
  /// Returns the permission state afterwards.
  Future<CallLogPermission> ensurePermission({
    PermissionExplainer? explain,
  }) async {
    try {
      var perm = await _callLog.status();
      if (perm == CallLogPermission.denied && !await _store.permissionAsked()) {
        await _store.setPermissionAsked();
        final go = explain == null ? true : await explain();
        if (go) await _callLog.request();
        perm = await _callLog.status();
      }
      return perm;
    } catch (e) {
      debugPrint('order_calls: ensurePermission failed: $e');
      return CallLogPermission.denied;
    }
  }

  /// Re-asks (banner tap): system dialog when it can still show, app settings
  /// when permanently denied. Returns the permission state afterwards.
  Future<CallLogPermission> reRequest() async {
    try {
      final perm = await _callLog.status();
      if (perm == CallLogPermission.permanentlyDenied) {
        await _callLog.openSettings();
        return perm;
      }
      if (perm == CallLogPermission.denied) await _callLog.request();
      return await _callLog.status();
    } catch (_) {
      return CallLogPermission.denied;
    }
  }

  Future<CallLogPermission> permissionStatus() => _callLog.status();

  /// Dials [phone] for [invoice]. Never blocks or fails the call itself.
  /// Returns whether the dialer was launched.
  Future<bool> dial({
    required String invoice,
    required String phone,
    PermissionExplainer? explain,
    bool readCallLog = true,
  }) async {
    var perm = CallLogPermission.unsupported;
    if (readCallLog) {
      try {
        perm = await _callLog.status();
        if (perm == CallLogPermission.denied &&
            !await _store.permissionAsked()) {
          await _store.setPermissionAsked();
          final go = explain == null ? true : await explain();
          if (go && await _callLog.request()) perm = CallLogPermission.granted;
        }
      } catch (e) {
        debugPrint('order_calls: permission step failed: $e');
      }
    }

    final dialedAt = _now();
    final launched = await _launch(phone);
    if (!launched) return false;

    if (perm == CallLogPermission.granted) {
      _pending.add(_PendingDial(invoice, phone, dialedAt));
    } else {
      // No call log to read (denied, web, iOS): record that the button was tapped.
      await _logTapOnly(invoice, phone, dialedAt);
    }
    return true;
  }

  Future<void> _logTapOnly(String invoice, String phone, int atMs) async {
    try {
      final payload = {
        'invoice': invoice,
        'phone': phone,
        'direction': 'Outgoing',
        'started_at': atMs,
        'duration_seconds': null,
        'device_call_id': null,
        'device_id': await _store.deviceId(),
        'pos_profile': _posProfileHint,
        'source': 'Tap Only',
      };
      _apply(await _repo.logCalls([payload]));
    } catch (e) {
      debugPrint('order_calls: tap-only log failed: $e');
    }
  }

  /// Reads new call-log rows and uploads those that belong to an open order or
  /// a number just dialed. Silent on every failure.
  Future<void> sync(
    List<OpenOrderPhone> openOrders, {
    String? posProfile,
  }) async {
    if (_syncing || kIsWeb) return;
    if (!_callLog.supported) {
      // iOS / desktop: nothing to read, but still tell the server this phone
      // is not tracked.
      _syncing = true;
      try {
        await _heartbeat(CallLogPermission.unsupported, posProfile);
      } finally {
        _syncing = false;
      }
      return;
    }
    _posProfileHint = posProfile ?? _posProfileHint;
    _syncing = true;
    try {
      final perm = await _callLog.status();
      if (perm != CallLogPermission.granted) {
        await _heartbeat(perm, posProfile);
        return;
      }
      final now = _now();
      _pending.removeWhere((p) => now - p.dialedAtMs > maxLookbackMs);
      final last = await _store.lastSyncMs();
      final floor = now - maxLookbackMs;
      final since = last == null
          ? floor
          : (last - overlapMs < floor ? floor : last - overlapMs);

      final calls = await _callLog.query(since);
      final deviceId = await _store.deviceId();
      final payload = buildPayload(
        calls: calls,
        openOrders: openOrders,
        pendingDials: [
          for (final p in _pending) OpenOrderPhone(p.invoice, p.phone),
        ],
        deviceId: deviceId,
        posProfile: posProfile,
      );

      for (var i = 0; i < payload.length; i += kMaxCallsPerRequest) {
        final end = (i + kMaxCallsPerRequest).clamp(0, payload.length);
        _apply(await _repo.logCalls(payload.sublist(i, end)));
      }
      // Only after every batch went through, so a failure re-reads the window.
      await _store.setLastSyncMs(now);
      final matchedKeys = {
        for (final p in payload)
          if (p['invoice'] != null) phoneKey(p['phone'] as String?),
      };
      _pending.removeWhere((p) => matchedKeys.contains(phoneKey(p.phone)));
      await _heartbeat(perm, posProfile);
    } catch (e) {
      debugPrint('order_calls: sync failed: $e');
    } finally {
      _syncing = false;
    }
  }

  /// A manager's phone: its call log is never read, but the server should
  /// list it as "not tracked" rather than missing.
  Future<void> reportNotTracked({String? posProfile}) async {
    if (kIsWeb) return;
    await _heartbeat(CallLogPermission.unsupported, posProfile);
  }

  /// Tells the server this phone's tracking state. At most once per 5 minutes
  /// unless the permission changed. Silent on failure.
  Future<void> _heartbeat(CallLogPermission perm, String? posProfile) async {
    final now = _now();
    final changed = _lastReportedPerm != perm;
    if (!changed && now - _lastHeartbeatMs < heartbeatIntervalMs) return;
    _lastReportedPerm = perm;
    _lastHeartbeatMs = now;
    try {
      int? lastCall;
      var seen = 0;
      if (perm == CallLogPermission.granted) {
        final rows = await _callLog.query(now - maxLookbackMs);
        seen = rows.length;
        for (final r in rows) {
          if (lastCall == null || r.dateMs > lastCall) lastCall = r.dateMs;
        }
      }
      final lastSync = await _store.lastSyncMs();
      final profile = posProfile ?? _posProfileHint;
      await _repo.reportCallDevice({
        'device_id': await _store.deviceId(),
        'permission': switch (perm) {
          CallLogPermission.granted => 'granted',
          CallLogPermission.denied => 'denied',
          CallLogPermission.permanentlyDenied => 'permanently_denied',
          CallLogPermission.unsupported => 'unsupported',
        },
        'tracking': perm == CallLogPermission.granted ? 1 : 0,
        if (profile != null && profile.isNotEmpty) 'pos_profile': profile,
        if (lastSync != null) 'last_sync_ms': lastSync,
        if (lastCall != null) 'last_call_ms': lastCall,
        'calls_seen_48h': seen,
        'platform': defaultTargetPlatform.name.toLowerCase(),
      });
    } catch (e) {
      debugPrint('order_calls: heartbeat failed: $e');
    }
  }

  void _apply(LogCallsResult r) {
    if (r.invoices.isEmpty) return;
    state = {...state, ...r.invoices};
  }

  /// Pure matching: which call-log rows go to which invoices. A pending dial
  /// wins for its own number; otherwise every open order with that phone gets
  /// the call.
  @visibleForTesting
  static List<Map<String, dynamic>> buildPayload({
    required List<DeviceCall> calls,
    required List<OpenOrderPhone> openOrders,
    required List<OpenOrderPhone> pendingDials,
    required String deviceId,
    String? posProfile,
  }) {
    final out = <Map<String, dynamic>>[];
    for (final c in calls) {
      final direction = switch (c.type) {
        DeviceCallType.outgoing => 'Outgoing',
        DeviceCallType.incoming ||
        DeviceCallType.missed ||
        DeviceCallType.rejected => 'Incoming',
        DeviceCallType.other => null,
      };
      if (direction == null || phoneKey(c.number).isEmpty) continue;

      final invoices = <String>{
        for (final p in pendingDials)
          if (phonesMatch(c.number, p.phone)) p.invoice,
        for (final o in openOrders)
          if (phonesMatch(c.number, o.phone)) o.invoice,
      };
      // No open order matched: still upload it once; the server matches by
      // phone itself or stores it as an unmatched branch-phone call.
      for (final inv
          in (invoices.isEmpty ? <String?>[null] : invoices.cast<String?>())) {
        out.add({
          'invoice': inv,
          'phone': c.number,
          'direction': direction,
          'started_at': c.dateMs,
          'duration_seconds': c.durationSeconds,
          'device_call_id': c.id,
          'device_id': deviceId,
          'source': 'Call Log',
          'pos_profile': posProfile,
        });
      }
    }
    return out;
  }
}

final callLogServiceProvider = Provider<CallLogService>(
  (ref) => ChannelCallLogService(),
);

final orderCallRepositoryProvider = Provider<OrderCallRepository>(
  (ref) => DioOrderCallRepository(ref.watch(dioProvider)),
);

final orderCallStoreProvider = Provider<OrderCallStore>(
  (ref) => PrefsOrderCallStore(),
);

final orderCallTrackerProvider =
    StateNotifierProvider<OrderCallTracker, Map<String, OrderCallStatus>>((
      ref,
    ) {
      return OrderCallTracker(
        callLog: ref.watch(callLogServiceProvider),
        repository: ref.watch(orderCallRepositoryProvider),
        store: ref.watch(orderCallStoreProvider),
      );
    });
