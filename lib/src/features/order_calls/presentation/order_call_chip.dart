import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/order_display_id.dart';
import '../order_call_models.dart';
import '../order_call_tracker.dart';
import 'call_checks_screen.dart' show canViewCallChecksProvider;
import 'order_call_l10n.dart';

enum OrderCallChipKind { called, noAnswer, notCalledUrgent, notCalledMuted, hidden }

/// Decides which chip a card shows. [state] is the Kanban column/status text.
OrderCallChipKind chipKindFor(String state, OrderCallStatus status) {
  final s = state.toLowerCase().replaceAll(RegExp(r'[\s_]+'), '');
  final open = s == 'received' || s == 'recieved' || s == 'inprogress';
  final late = s == 'outfordelivery' || s == 'delivered';
  if (status.hasAnswered) return OrderCallChipKind.called;
  if (status.hasCalls) return OrderCallChipKind.noAnswer;
  if (open) return OrderCallChipKind.notCalledUrgent;
  if (late) return OrderCallChipKind.notCalledMuted;
  return OrderCallChipKind.hidden;
}

String _hhmm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Compact call-status chip. Pure: all inputs are parameters.
class OrderCallChip extends StatelessWidget {
  const OrderCallChip({
    super.key,
    required this.state,
    required this.status,
    this.onTap,
  });

  final String state;
  final OrderCallStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final kind = chipKindFor(state, status);
    if (kind == OrderCallChipKind.hidden) return const SizedBox.shrink();

    late final String label;
    late final Color fg;
    Color? bg;
    Color? border;
    late final IconData icon;
    switch (kind) {
      case OrderCallChipKind.called:
        final at = status.lastCallAt;
        label = tr(context, 'Called${at == null ? '' : ' ${_hhmm(at)}'}',
            'تم الاتصال${at == null ? '' : ' ${_hhmm(at)}'}');
        fg = Colors.green.shade800;
        bg = Colors.green.shade50;
        icon = Icons.phone_in_talk;
      case OrderCallChipKind.noAnswer:
        label = tr(context, 'No answer ×${status.callCount}',
            'لم يرد ×${status.callCount}');
        fg = Colors.amber.shade900;
        bg = Colors.amber.shade50;
        icon = Icons.phone_missed;
      case OrderCallChipKind.notCalledUrgent:
        label = tr(context, 'Not called', 'لم يتم الاتصال');
        fg = Colors.red.shade700;
        border = Colors.red.shade400;
        icon = Icons.phone_disabled;
      case OrderCallChipKind.notCalledMuted:
        label = tr(context, 'Not called', 'لم يتم الاتصال');
        fg = Colors.grey.shade700;
        bg = Colors.grey.shade200;
        icon = Icons.phone_disabled;
      case OrderCallChipKind.hidden:
        return const SizedBox.shrink();
    }

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          border: border == null ? null : Border.all(color: border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 10, color: fg, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Chip wired to the tracker: shows the freshest of the board payload and what
/// this device just uploaded, and opens the call list on tap.
class OrderCallBadge extends ConsumerWidget {
  const OrderCallBadge({
    super.key,
    required this.invoice,
    this.wooOrderId,
    required this.state,
    required this.baseStatus,
  });

  final String invoice;
  final int? wooOrderId;
  final String state;
  final OrderCallStatus baseStatus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Only managers and line managers see call status.
    if (!ref.watch(canViewCallChecksProvider)) return const SizedBox.shrink();
    final overlay = ref.watch(
      orderCallTrackerProvider.select((m) => m[invoice]),
    );
    final status = (overlay != null && overlay.callCount >= baseStatus.callCount)
        ? overlay
        : baseStatus;
    if (chipKindFor(state, status) == OrderCallChipKind.hidden) {
      return const SizedBox.shrink();
    }
    // The gap lives here, so a card without a chip keeps its old height.
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 2),
      child: OrderCallChip(
        state: state,
        status: status,
        onTap: () => showOrderCallsSheet(
          context,
          invoice,
          wooOrderId: wooOrderId,
        ),
      ),
    );
  }
}

final orderCallsProvider =
    FutureProvider.autoDispose.family<List<OrderCallEntry>, String>((ref, invoice) {
  return ref.watch(orderCallRepositoryProvider).getOrderCalls(invoice);
});

Future<void> showOrderCallsSheet(
  BuildContext context,
  String invoice, {
  int? wooOrderId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _OrderCallsSheet(invoice: invoice, wooOrderId: wooOrderId),
  );
}

class _OrderCallsSheet extends ConsumerWidget {
  const _OrderCallsSheet({required this.invoice, this.wooOrderId});
  final String invoice;
  final int? wooOrderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calls = ref.watch(orderCallsProvider(invoice));
    final shownId = orderDisplayId(invoice, wooOrderId: wooOrderId);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                tr(context, 'Calls for $shownId', 'مكالمات $shownId'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: calls.when(
                loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(tr(context, 'Could not load calls', 'تعذر تحميل المكالمات')),
                ),
                data: (list) => list.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(tr(context, 'No calls logged yet', 'لا توجد مكالمات مسجلة')),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (_, i) => _CallTile(entry: list[i]),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CallTile extends StatelessWidget {
  const _CallTile({required this.entry});
  final OrderCallEntry entry;

  @override
  Widget build(BuildContext context) {
    final out = entry.direction == 'Outgoing';
    final when = entry.startedAt;
    final dur = entry.durationSeconds;
    final tapOnly = entry.source == 'Tap Only';
    final parts = <String>[
      if (when != null)
        '${when.year}-${when.month.toString().padLeft(2, '0')}-${when.day.toString().padLeft(2, '0')} ${_hhmm(when)}',
      if (tapOnly)
        tr(context, 'Tap only', 'ضغطة فقط')
      else if (dur != null)
        '${dur}s',
      if ((entry.loggedByName ?? entry.loggedBy ?? '').isNotEmpty)
        (entry.loggedByName ?? entry.loggedBy)!,
    ];
    return ListTile(
      dense: true,
      leading: Icon(
        out ? Icons.call_made : Icons.call_received,
        color: entry.answered ? Colors.green : Colors.amber.shade800,
      ),
      title: Text(
        '${entry.phone}  ·  ${entry.answered ? tr(context, 'Answered', 'تم الرد') : tr(context, 'Not answered', 'لم يرد')}',
      ),
      subtitle: Text(parts.join('  ·  ')),
      trailing: entry.beforeDispatch
          ? null
          : Tooltip(
              message: tr(context, 'After dispatch', 'بعد الإرسال'),
              child: const Icon(Icons.local_shipping, size: 16),
            ),
    );
  }
}
