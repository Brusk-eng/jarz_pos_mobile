import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/user_service.dart';
import '../../kanban/providers/kanban_provider.dart';
import '../../pos/state/pos_notifier.dart';
import '../call_log_service.dart';
import '../order_call_tracker.dart';
import 'order_call_sync_host.dart' show tracksDeviceCalls;

/// Permission shown by the board / POS banner (null until first read).
final callLogPermissionProvider = StateProvider<CallLogPermission?>((ref) => null);

/// Session-wide call tracking: one lifecycle observer and one 5-minute timer
/// for the whole app, whichever screen is open. Started by [OrderCallSyncHost]
/// on the screens branch logins and managers land on; `start()` is idempotent
/// so several hosts in the tree never double the timers.
class OrderCallBackground with WidgetsBindingObserver {
  OrderCallBackground(this._ref);
  final Ref _ref;

  static const _openStates = {'received', 'recieved', 'in_progress', 'out_for_delivery'};

  Timer? _timer;
  bool _started = false;
  bool? _tracks;

  bool get started => _started;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => syncNow());
    _ref.onDispose(stop);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    if (_started) WidgetsBinding.instance.removeObserver(this);
    _started = false;
  }

  /// Whether this login's call log is uploaded. Null while roles are unknown.
  Future<bool?> tracking() async {
    if (_tracks != null) return _tracks;
    try {
      final roles = await _ref.read(userRolesFutureProvider.future);
      _tracks = tracksDeviceCalls(roles);
    } catch (_) {
      return null;
    }
    return _tracks;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Back from app settings: re-read the permission, then upload.
      syncNow();
    }
  }

  String? _profileHint(KanbanState? board) {
    if (board != null && board.selectedBranches.length == 1) {
      return board.selectedBranches.first;
    }
    try {
      final p = _ref.read(posNotifierProvider).selectedProfile?['name'];
      if (p != null && '$p'.isNotEmpty) return '$p';
    } catch (_) {}
    return null;
  }

  Future<void> syncNow() async {
    try {
      final tracks = await tracking();
      if (tracks == null) return;
      final tracker = _ref.read(orderCallTrackerProvider.notifier);
      // The board is read only if something already built it: reading it cold
      // would start a full invoice load on a screen that never asked for one.
      final board = _ref.exists(kanbanProvider) ? _ref.read(kanbanProvider) : null;
      final profile = _profileHint(board);
      if (!tracks) {
        await tracker.reportNotTracked(posProfile: profile);
        return;
      }
      final perm = await tracker.permissionStatus();
      _ref.read(callLogPermissionProvider.notifier).state = perm;
      final open = <OpenOrderPhone>[];
      if (board != null) {
        for (final entry in board.invoices.entries) {
          final key = entry.key.toLowerCase().replaceAll(' ', '_');
          if (!_openStates.contains(key)) continue;
          for (final inv in entry.value) {
            final phone = inv.phone ?? inv.customerPhone ?? '';
            if (phone.isNotEmpty) open.add(OpenOrderPhone(inv.name, phone));
          }
        }
      }
      await tracker.sync(open, posProfile: profile);
    } catch (_) {
      // Call tracking must never disturb the screen it runs behind.
    }
  }
}

final orderCallBackgroundProvider =
    Provider<OrderCallBackground>((ref) => OrderCallBackground(ref));
