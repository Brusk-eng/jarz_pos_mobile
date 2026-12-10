import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/kanban_models.dart';
import '../providers/kanban_clock_provider.dart';
import '../../pos/state/factory_fulfilment_providers.dart';

/// Colours for the delivery-time cue on a Kanban card.
///
/// The cue is a solid band across the top of the card plus a thick border in
/// [border]. The card body itself stays white on purpose: any tint strong
/// enough to notice pushes the card's grey secondary text (Colors.grey[600],
/// 4.6:1 on white) below the WCAG AA 4.5:1 minimum. Every [band]/[text] pair
/// here is checked against AA in invoice_card_delivery_urgency_test.dart.
class DeliveryUrgencyPalette {
  const DeliveryUrgencyPalette({
    required this.border,
    required this.band,
    required this.text,
  });

  final Color border;
  final Color band;
  final Color text;
}

const _latePalette = DeliveryUrgencyPalette(
  border: Color(0xFFD32F2F), // red 700
  band: Color(0xFFB71C1C), // red 900 — white text 6.6:1
  text: Colors.white,
);

const _dueSoonPalette = DeliveryUrgencyPalette(
  border: Color(0xFFF9A825), // yellow 800
  band: Color(0xFFF9A825),
  text: Color(0xFF3E2723), // brown 900 — 7.0:1 on the yellow
);

const _stalePalette = DeliveryUrgencyPalette(
  border: Color(0xFF3B0A0A), // near-black deep red
  band: Color(0xFF3B0A0A),
  text: Colors.white, // 17:1
);

DeliveryUrgencyPalette? deliveryUrgencyPalette(DeliveryUrgency urgency) {
  switch (urgency) {
    case DeliveryUrgency.stale:
      return _stalePalette;
    case DeliveryUrgency.late:
      return _latePalette;
    case DeliveryUrgency.dueSoon:
      return _dueSoonPalette;
    case DeliveryUrgency.none:
      return null;
  }
}

/// Text for the band, e.g. "Late 25 min", "Due in 1h 20m" or
/// "2 days overdue · check or cancel".
///
/// Strings are inline (EN/AR) rather than in the .arb files so the change ships
/// as a Shorebird patch.
String deliveryUrgencyText({
  required DeliveryUrgency urgency,
  required DateTime start,
  required DateTime now,
  required bool arabic,
}) {
  final gap = urgency == DeliveryUrgency.dueSoon
      ? start.difference(now)
      : now.difference(start);
  switch (urgency) {
    case DeliveryUrgency.stale:
      final days = gap.inDays < 1 ? 1 : gap.inDays;
      return arabic
          ? 'متأخر ${_arabicDays(days)} · راجِع أو ألغِ الطلب'
          : '${days == 1 ? '1 day' : '$days days'} overdue · check or cancel';
    case DeliveryUrgency.late:
      final amount = _formatGap(gap, arabic: arabic);
      return arabic ? 'متأخر $amount' : 'Late $amount';
    case DeliveryUrgency.dueSoon:
      final amount = _formatGap(gap, arabic: arabic);
      return arabic ? 'يخرج خلال $amount' : 'Due in $amount';
    case DeliveryUrgency.none:
      return '';
  }
}

String _arabicDays(int days) {
  if (days == 1) return 'يوم';
  if (days == 2) return 'يومين';
  if (days <= 10) return '$days أيام';
  return '$days يوم';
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

/// A solid band across the top of the Kanban card saying how late, or how soon
/// due, the delivery is. Watches the board clock itself, so the minutes count
/// up while the card around it only rebuilds when the colour changes.
class DeliveryUrgencyStrip extends ConsumerWidget {
  const DeliveryUrgencyStrip({super.key, required this.invoice});

  final InvoiceCard invoice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = kanbanNow(ref.watch(kanbanClockProvider));
    // A Factory Desk card is judged against the end of its window.
    final factoryDesk = invoice.isOnFactoryDesk(
      ref.watch(factoryDeskProfileNamesProvider),
    );
    final urgency = invoice.deliveryUrgencyAt(now, factoryDesk: factoryDesk);
    final start = invoice.deliveryDeadline(factoryDesk: factoryDesk);
    final palette = deliveryUrgencyPalette(urgency);
    if (palette == null || start == null) {
      return const SizedBox.shrink();
    }
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final icon = switch (urgency) {
      DeliveryUrgency.stale => Icons.error,
      DeliveryUrgency.late => Icons.warning_amber_rounded,
      _ => Icons.schedule,
    };
    return Container(
      key: ValueKey('delivery-urgency-${urgency.name}'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: palette.band,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(10),
          topRight: Radius.circular(10),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: palette.text),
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
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: palette.text,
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
