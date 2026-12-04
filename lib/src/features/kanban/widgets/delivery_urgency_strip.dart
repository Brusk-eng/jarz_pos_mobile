import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/kanban_models.dart';
import '../providers/kanban_clock_provider.dart';

/// Red for a late order, yellow for one due within two hours.
Color deliveryUrgencyColor(DeliveryUrgency urgency) {
  switch (urgency) {
    case DeliveryUrgency.late:
      return const Color(0xFFD32F2F); // red 700
    case DeliveryUrgency.dueSoon:
      return const Color(0xFFF9A825); // yellow 800
    case DeliveryUrgency.none:
      return Colors.transparent;
  }
}

/// Text for the strip, e.g. "Late 25 min" or "Due in 1h 20m".
///
/// Strings are inline (EN/AR) rather than in the .arb files so the change ships
/// as a Shorebird patch.
String deliveryUrgencyText({
  required DeliveryUrgency urgency,
  required DateTime start,
  required DateTime now,
  required bool arabic,
}) {
  final gap = urgency == DeliveryUrgency.late
      ? now.difference(start)
      : start.difference(now);
  final amount = _formatGap(gap, arabic: arabic);
  if (urgency == DeliveryUrgency.late) {
    return arabic ? 'متأخر $amount' : 'Late $amount';
  }
  return arabic ? 'يخرج خلال $amount' : 'Due in $amount';
}

String _formatGap(Duration gap, {required bool arabic}) {
  final minutes = gap.inMinutes < 1 ? 1 : gap.inMinutes;
  if (minutes < 60) return arabic ? '$minutes د' : '$minutes min';
  if (minutes < 24 * 60) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (m == 0) return arabic ? '$h س' : '${h}h';
    return arabic ? '$h س $m د' : '${h}h ${m}m';
  }
  final days = minutes ~/ (24 * 60);
  return arabic ? '$days يوم' : '${days}d';
}

/// A one-line strip on the Kanban card saying how late, or how soon due, the
/// delivery is. Watches the board clock itself, so the minutes count up while
/// the card around it only rebuilds when the colour changes.
class DeliveryUrgencyStrip extends ConsumerWidget {
  const DeliveryUrgencyStrip({super.key, required this.invoice});

  final InvoiceCard invoice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = kanbanNow(ref.watch(kanbanClockProvider));
    final urgency = invoice.deliveryUrgencyAt(now);
    final start = invoice.deliveryStartDateTime;
    if (urgency == DeliveryUrgency.none || start == null) {
      return const SizedBox.shrink();
    }
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final color = deliveryUrgencyColor(urgency);
    final isLate = urgency == DeliveryUrgency.late;
    final foreground = isLate ? color : const Color(0xFF8D6E00);
    return Container(
      key: ValueKey('delivery-urgency-${urgency.name}'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isLate ? 0.12 : 0.18),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          Icon(
            isLate ? Icons.alarm : Icons.schedule,
            size: 14,
            color: foreground,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              deliveryUrgencyText(
                urgency: urgency,
                start: start,
                now: now,
                arabic: arabic,
              ),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: foreground,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
