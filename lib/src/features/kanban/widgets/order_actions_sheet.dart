// The order card's three-dot menu, as a grouped bottom sheet.
//
// It used to be one flat popup of up to 17 equal lines, and staff had to read
// all of it to find one action. Here the everyday actions are tiles on top, the
// rest sit under Order / Delivery / Money, and Return / Cancel are kept apart
// at the bottom. Every action is still two taps away.
//
// The sheet only picks: it pops with an [OrderAction] and the card runs it.
// Which actions apply to an order is also the card's decision; what is not
// passed in is simply not shown.
//
// Strings are inline Arabic/English because an `.arb` edit forces a full APK.
library;

import 'package:flutter/material.dart';

enum OrderAction {
  addNote,
  editAddress,
  addPin,
  sendInDrive,
  shareTrackingLink,
  print,
  shareReceipt,
  whatsappReceipt,
  whatsappReceiptCustomer,
  transferOrder,
  changeDeliverySlot,
  editInvoice,
  setDeliveryIncome,
  cancelOrder,
  returnOrder,
  changeCollectionMethod,
  requestCustomShipping,
}

/// One tappable entry.
@immutable
class OrderActionItem {
  const OrderActionItem(
    this.action,
    this.icon,
    this.label, {
    this.enabled = true,
    this.disabledReason,
    this.extra,
  });

  final OrderAction action;
  final IconData icon;
  final String label;
  final bool enabled;

  /// Why the entry cannot be used. Shown only when [enabled] is false.
  final String? disabledReason;

  /// A second, highlighted action on the same line ("Add location").
  final OrderActionItem? extra;
}

@immutable
class OrderActionGroup {
  const OrderActionGroup(this.title, this.items);

  final String title;
  final List<OrderActionItem> items;
}

/// Opens the sheet; completes with the chosen action, or null when dismissed.
Future<OrderAction?> showOrderActionsSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  required List<OrderActionItem> quick,
  required List<OrderActionGroup> groups,
  required List<OrderActionItem> danger,
}) {
  return showModalBottomSheet<OrderAction>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => OrderActionsSheet(
      title: title,
      subtitle: subtitle,
      quick: quick,
      groups: groups,
      danger: danger,
    ),
  );
}

class OrderActionsSheet extends StatelessWidget {
  const OrderActionsSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.quick,
    required this.groups,
    required this.danger,
  });

  final String title;
  final String subtitle;
  final List<OrderActionItem> quick;
  final List<OrderActionGroup> groups;
  final List<OrderActionItem> danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void pick(OrderActionItem item) => Navigator.of(context).pop(item.action);
    final reasons = {
      for (final item in danger)
        if (!item.enabled && item.disabledReason != null) item.disabledReason!,
    };

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const ValueKey('order_actions_sheet'),
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (subtitle.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: Colors.grey[700],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, item) in quick.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: _QuickTile(item, () => pick(item))),
                    ],
                  ],
                ),
              ),
            ),
            for (final group in groups)
              if (group.items.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(
                    group.title,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                for (final item in group.items)
                  _ActionRow(item, onPick: pick),
              ],
            if (danger.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Divider(height: 1),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    for (final (i, item) in danger.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          key: ValueKey(item.action),
                          onPressed: item.enabled ? () => pick(item) : null,
                          icon: Icon(item.icon, size: 18),
                          label: Text(item.label, textAlign: TextAlign.center),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red[800],
                            minimumSize: const Size.fromHeight(44),
                            side: BorderSide(
                              color: item.enabled
                                  ? Colors.red.shade200
                                  : Colors.grey.shade300,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              for (final reason in reasons)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                  child: Text(
                    reason,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.grey[700],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile(this.item, this.onTap);

  final OrderActionItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey(item.action),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            child: Column(
              children: [
                Icon(item.icon, size: 20),
                const SizedBox(height: 4),
                Text(
                  item.label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow(this.item, {required this.onPick});

  final OrderActionItem item;
  final ValueChanged<OrderActionItem> onPick;

  @override
  Widget build(BuildContext context) {
    final extra = item.extra;
    return InkWell(
      key: ValueKey(item.action),
      onTap: () => onPick(item),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Icon(item.icon, size: 20, color: Colors.grey[700]),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  item.label,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              if (extra != null)
                TextButton.icon(
                  key: ValueKey(extra.action),
                  onPressed: () => onPick(extra),
                  icon: Icon(extra.icon, size: 16),
                  label: Text(extra.label),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.orange[900],
                    backgroundColor: Colors.orange[50],
                    visualDensity: VisualDensity.compact,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
