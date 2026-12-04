import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/user_service.dart';
import '../order_call_tracker.dart';
import 'order_call_l10n.dart';
import 'order_call_sync_host.dart' show tracksDeviceCalls;

/// Dials a customer through the tracker so the call is attributed to
/// [invoice]. The first time on Android it explains why call-log access is
/// wanted before the system dialog. Returns whether the dialer opened.
Future<bool> dialOrderCustomer(
  BuildContext context,
  WidgetRef ref, {
  required String invoice,
  required String phone,
}) async {
  // Only branch staff phones read the call log; a manager's own phone just
  // dials and records the tap.
  var tracks = false;
  try {
    tracks = tracksDeviceCalls(await ref.read(userRolesFutureProvider.future));
  } catch (_) {}
  if (!context.mounted) return false;
  return ref
      .read(orderCallTrackerProvider.notifier)
      .dial(
        invoice: invoice,
        phone: phone,
        readCallLog: tracks,
        explain: () => showCallLogExplainer(context),
      );
}

/// Plain-language notice shown before the system call-log dialog.
Future<bool> showCallLogExplainer(BuildContext context) async {
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr(ctx, 'Call recording notice', 'تنبيه تسجيل المكالمات')),
      content: Text(
        tr(
          ctx,
          'Calls made and received on this company phone are recorded: the number, time and duration (not the audio). Managers can see them. Allow access to the call log on the next screen.',
          'يتم تسجيل المكالمات الصادرة والواردة على هاتف الشركة هذا: الرقم والوقت والمدة (وليس الصوت). يمكن للمديرين الاطلاع عليها. اسمح بالوصول إلى سجل المكالمات في الشاشة التالية.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(tr(ctx, 'Not now', 'ليس الآن')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(tr(ctx, 'Continue', 'متابعة')),
        ),
      ],
    ),
  );
  return ok ?? false;
}
