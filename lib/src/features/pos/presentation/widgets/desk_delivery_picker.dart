import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/localized_formatters.dart';
import '../../domain/models/delivery_slot.dart';
import '../../domain/models/desk_delivery.dart';

/// The Factory Desk's delivery time: a date, plus an optional time window.
/// The desk has no slot grid, so this replaces [DeliverySlotSelection] there.
class DeskDeliveryPicker extends StatelessWidget {
  const DeskDeliveryPicker({
    super.key,
    required this.selectedSlot,
    required this.onChanged,
    this.enabled = true,
    this.today,
  });

  /// The cart's selected slot, as [DeskDelivery.toSlot] built it.
  final DeliverySlot? selectedSlot;
  final ValueChanged<DeskDelivery?> onChanged;
  final bool enabled;

  /// The first day the picker offers. Defaults to now; tests pin it.
  final DateTime? today;

  Future<void> _pickDate(BuildContext context, DeskDelivery? current) async {
    final now = today ?? DateTime.now();
    final first = DateTime(now.year, now.month, now.day);
    final initial = current == null || current.date.isBefore(first)
        ? first
        : current.date;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: first.add(const Duration(days: 180)),
    );
    if (picked == null) return;
    onChanged(
      current == null ? DeskDelivery(date: picked) : current.withDate(picked),
    );
  }

  Future<void> _pickWindow(BuildContext context, DeskDelivery current) async {
    final l10n = context.l10n;
    final from = await showTimePicker(
      context: context,
      helpText: l10n.deskDeliveryWindowFrom,
      initialTime: current.fromMinutes == null
          ? const TimeOfDay(hour: 10, minute: 0)
          : TimeOfDay(
              hour: current.fromMinutes! ~/ 60,
              minute: current.fromMinutes! % 60,
            ),
    );
    if (from == null || !context.mounted) return;
    final fromMinutes = from.hour * 60 + from.minute;
    final suggestedTo = current.toMinutes != null &&
            current.toMinutes! > fromMinutes
        ? current.toMinutes!
        : (fromMinutes + 120).clamp(fromMinutes + 1, 24 * 60 - 1);
    final to = await showTimePicker(
      context: context,
      helpText: l10n.deskDeliveryWindowTo,
      initialTime: TimeOfDay(hour: suggestedTo ~/ 60, minute: suggestedTo % 60),
    );
    if (to == null || !context.mounted) return;
    final toMinutes = to.hour * 60 + to.minute;
    if (!DeskDelivery.isValidWindow(fromMinutes, toMinutes)) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(l10n.deskDeliveryWindowInvalid),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }
    onChanged(current.withWindow(fromMinutes, toMinutes));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final current = DeskDelivery.fromSlot(selectedSlot);
    final dateText = current == null
        ? l10n.deskDeliveryPickDate
        : formatDate(context, current.date, pattern: 'EEE d MMM yyyy');
    final windowText = current != null && current.hasWindow
        ? l10n.deskDeliveryWindowValue(
            DeskDelivery.clock(current.fromMinutes!),
            DeskDelivery.clock(current.toMinutes!),
          )
        : null;

    return Card(
      key: const ValueKey('desk-delivery-picker'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.deskDeliveryTitle,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(l10n.deskDeliveryHint, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('desk-delivery-date'),
              onPressed: enabled ? () => _pickDate(context, current) : null,
              icon: const Icon(Icons.calendar_today),
              label: Text(dateText),
            ),
            if (current != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('desk-delivery-window'),
                      onPressed: enabled
                          ? () => _pickWindow(context, current)
                          : null,
                      icon: const Icon(Icons.schedule),
                      label: Text(windowText ?? l10n.deskDeliveryAddWindow),
                    ),
                  ),
                  if (windowText != null)
                    IconButton(
                      key: const ValueKey('desk-delivery-window-clear'),
                      tooltip: l10n.deskDeliveryClearWindow,
                      onPressed: enabled
                          ? () => onChanged(current.withoutWindow())
                          : null,
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
