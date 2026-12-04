import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter/material.dart';

import '../../../core/constants/business_constants.dart';
import '../../../core/network/user_service.dart';
import '../call_log_service.dart';
import '../order_call_tracker.dart';
import 'order_call_background.dart';
import 'order_call_dial.dart';
import 'order_call_l10n.dart';

/// Whether this device's call log is uploaded: only branch accounts (POS User
/// or Jarz POS Staff — production branch logins hold POS User) outside the
/// manager tier. Managers, line managers and POS/System Managers run the app on
/// their own phones, whose calls must never leave the device.
bool tracksDeviceCalls(UserRoles roles) =>
    (roles.isJarzPosStaff || roles.roles.contains(RoleNames.posUser)) &&
    !roles.canActAsLineManager;

/// Wrap a screen in this: it starts the session-wide call tracking (once,
/// whichever screens mount it), asks for call-log access the first time, and
/// shows the "Call log access is off" banner on branch phones.
class OrderCallSyncHost extends ConsumerStatefulWidget {
  const OrderCallSyncHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<OrderCallSyncHost> createState() => _OrderCallSyncHostState();
}

class _OrderCallSyncHostState extends ConsumerState<OrderCallSyncHost> {
  bool _tracks = false;

  @override
  void initState() {
    super.initState();
    ref.read(orderCallBackgroundProvider).start();
    WidgetsBinding.instance.addPostFrameCallback((_) => _startup());
  }

  Future<void> _startup() async {
    final bg = ref.read(orderCallBackgroundProvider);
    final tracks = await bg.tracking();
    if (!mounted || tracks == null) return;
    setState(() => _tracks = tracks);
    if (tracks) {
      final perm = await ref.read(orderCallTrackerProvider.notifier).ensurePermission(
            explain: () => showCallLogExplainer(context),
          );
      if (!mounted) return;
      ref.read(callLogPermissionProvider.notifier).state = perm;
    }
    unawaited(bg.syncNow());
  }

  Future<void> _fixPermission() async {
    final perm = await ref.read(orderCallTrackerProvider.notifier).reRequest();
    if (!mounted) return;
    ref.read(callLogPermissionProvider.notifier).state = perm;
    if (perm == CallLogPermission.granted) {
      unawaited(ref.read(orderCallBackgroundProvider).syncNow());
    }
  }

  @override
  Widget build(BuildContext context) {
    final perm = ref.watch(callLogPermissionProvider);
    final off = _tracks &&
        (perm == CallLogPermission.denied ||
            perm == CallLogPermission.permanentlyDenied);
    // Same widget structure with and without the banner, so the screen below
    // keeps its state when the permission flips.
    return Column(
      children: [
        if (off)
          SafeArea(
            bottom: false,
            child: Material(
              color: Colors.amber.shade100,
              child: InkWell(
                onTap: _fixPermission,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    children: [
                      Icon(Icons.phone_disabled, size: 16, color: Colors.amber.shade900),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr(context, 'Call log access is off', 'تسجيل المكالمات متوقف'),
                          style: TextStyle(fontSize: 12, color: Colors.amber.shade900),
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
          )
        else
          const SizedBox.shrink(),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: off,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}
