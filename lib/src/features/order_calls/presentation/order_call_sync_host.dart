import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter/material.dart';

import '../../../core/constants/business_constants.dart';
import '../../../core/network/user_service.dart';
import '../../kanban/providers/kanban_provider.dart';
import '../../pos/state/pos_notifier.dart';
import '../call_log_service.dart';
import '../order_call_tracker.dart';
import 'order_call_dial.dart';
import 'order_call_l10n.dart';

/// Whether this device's call log is uploaded: only branch accounts (POS User
/// or Jarz POS Staff — production branch logins hold POS User) outside the
/// manager tier. Managers, line managers and POS/System Managers run the app on
/// their own phones, whose calls must never leave the device.
bool tracksDeviceCalls(UserRoles roles) =>
    (roles.isJarzPosStaff || roles.roles.contains(RoleNames.posUser)) &&
    !roles.canActAsLineManager;

/// Wrap the Kanban board in this: it uploads new call-log rows when the app
/// returns to the foreground and every 5 minutes while the board is open.
class OrderCallSyncHost extends ConsumerStatefulWidget {
  const OrderCallSyncHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<OrderCallSyncHost> createState() => _OrderCallSyncHostState();
}

class _OrderCallSyncHostState extends ConsumerState<OrderCallSyncHost>
    with WidgetsBindingObserver {
  static const _openStates = {
    'received',
    'recieved',
    'in_progress',
    'out_for_delivery',
  };
  Timer? _timer;
  CallLogPermission? _perm;
  bool? _tracks;

  Future<bool> _tracking() async {
    if (_tracks != null) return _tracks!;
    try {
      final roles = await ref.read(userRolesFutureProvider.future);
      _tracks = tracksDeviceCalls(roles);
    } catch (_) {
      return false; // unknown roles: do nothing, try again next time
    }
    return _tracks!;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _sync());
    WidgetsBinding.instance.addPostFrameCallback((_) => _startup());
  }

  Future<void> _startup() async {
    if (!mounted || !await _tracking() || !mounted) return;
    final tracker = ref.read(orderCallTrackerProvider.notifier);
    final perm = await tracker.ensurePermission(
      explain: () => showCallLogExplainer(context),
    );
    if (!mounted) return;
    setState(() => _perm = perm);
    _sync();
  }

  Future<void> _fixPermission() async {
    final perm = await ref.read(orderCallTrackerProvider.notifier).reRequest();
    if (!mounted) return;
    setState(() => _perm = perm);
    if (perm == CallLogPermission.granted) _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _tracks == true) {
      // Back from app settings: re-read the permission, then upload.
      ref.read(orderCallTrackerProvider.notifier).permissionStatus().then((p) {
        if (mounted) setState(() => _perm = p);
        _sync();
      });
    }
  }

  void _sync() {
    if (!mounted || _tracks != true) return;
    try {
      final board = ref.read(kanbanProvider);
      final open = <OpenOrderPhone>[];
      for (final entry in board.invoices.entries) {
        final key = entry.key.toLowerCase().replaceAll(' ', '_');
        if (!_openStates.contains(key)) continue;
        for (final inv in entry.value) {
          final phone = inv.phone ?? inv.customerPhone ?? '';
          if (phone.isNotEmpty) open.add(OpenOrderPhone(inv.name, phone));
        }
      }
      String? profile;
      if (board.selectedBranches.length == 1) {
        profile = board.selectedBranches.first;
      } else {
        final p = ref.read(posNotifierProvider).selectedProfile?['name'];
        if (p != null && '$p'.isNotEmpty) profile = '$p';
      }
      unawaited(
        ref
            .read(orderCallTrackerProvider.notifier)
            .sync(open, posProfile: profile),
      );
    } catch (_) {
      // Call tracking must never disturb the board.
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final off =
        _perm == CallLogPermission.denied ||
        _perm == CallLogPermission.permanentlyDenied;
    if (!off) return widget.child;
    return Column(
      children: [
        Material(
          color: Colors.amber.shade100,
          child: InkWell(
            onTap: _fixPermission,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  Icon(
                    Icons.phone_disabled,
                    size: 16,
                    color: Colors.amber.shade900,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(
                        context,
                        'Call log access is off',
                        'تسجيل المكالمات متوقف',
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.amber.shade900,
                      ),
                    ),
                  ),
                  Text(
                    tr(context, 'Allow', 'اسمح'),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.amber.shade900,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}
