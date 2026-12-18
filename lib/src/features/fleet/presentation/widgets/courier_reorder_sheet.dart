import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/user_error_message.dart';
import '../../../../theme/pos_theme.dart';
import '../../data/fleet_repository.dart';
import '../../data/models/courier_tracking_models.dart';
import '../../data/models/fleet_models.dart';
import '../courier_tracking_labels.dart';

/// What the sheet did, so the opener knows whether to refresh.
enum CourierReorderResult { saved, reset }

/// Drag-to-reorder list of one courier's stops. Save pins the order for the
/// courier ([FleetRepository.setCourierStopOrder]); "Back to automatic order"
/// hands it back to the optimiser. Pops with a [CourierReorderResult] after a
/// successful call; a failure stays on the sheet with the server's sentence.
class CourierReorderSheet extends ConsumerStatefulWidget {
  const CourierReorderSheet({
    super.key,
    required this.courier,
    required this.orders,
    required this.manualOrder,
  });

  final CourierPosition courier;

  /// The stops in their current route order.
  final List<CourierOrderInHand> orders;

  /// A manager order is already in force (enables "Back to automatic").
  final bool manualOrder;

  @override
  ConsumerState<CourierReorderSheet> createState() =>
      _CourierReorderSheetState();
}

class _CourierReorderSheetState extends ConsumerState<CourierReorderSheet> {
  late final List<CourierOrderInHand> _items = [...widget.orders];
  bool _busy = false;
  String? _error;

  bool get _changed {
    for (var i = 0; i < _items.length; i++) {
      if (_items[i].invoice != widget.orders[i].invoice) return true;
    }
    return false;
  }

  void _onReorder(int oldIndex, int newIndex) {
    setState(() {
      final item = _items.removeAt(oldIndex);
      _items.insert(newIndex, item);
      _error = null;
    });
  }

  Future<void> _run(
    Future<void> Function(FleetRepository repo) call,
    CourierReorderResult result,
  ) async {
    final courier = widget.courier;
    if (!courier.canLoadRoute) return;
    final l10n = context.l10n;
    final navigator = Navigator.of(context);
    final repo = ref.read(fleetRepositoryProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await call(repo);
      if (!mounted) return;
      navigator.pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = userErrorMessageFor(
          l10n,
          error,
          fallback: l10n.commonError,
        );
      });
    }
  }

  Future<void> _save() => _run(
    (repo) => repo.setCourierStopOrder(
      partyType: widget.courier.partyType!,
      party: widget.courier.party!,
      invoices: [for (final o in _items) o.invoice],
    ),
    CourierReorderResult.saved,
  );

  Future<void> _reset() => _run(
    (repo) => repo.resetCourierStopOrder(
      partyType: widget.courier.partyType!,
      party: widget.courier.party!,
    ),
    CourierReorderResult.reset,
  );

  @override
  Widget build(BuildContext context) {
    final labels = CourierTrackingLabels.of(context);
    final theme = Theme.of(context);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 2),
              child: Text(
                labels.reorderTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: PosBrand.plum,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 8),
              child: Text(labels.reorderHint, style: theme.textTheme.bodySmall),
            ),
            Flexible(
              child: ReorderableListView.builder(
                key: const ValueKey('courier-reorder-list'),
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                itemCount: _items.length,
                onReorderItem: _busy ? (_, _) {} : _onReorder,
                itemBuilder: (context, i) {
                  final order = _items[i];
                  return ListTile(
                    key: ValueKey('reorder-${order.invoice}'),
                    dense: true,
                    leading: CircleAvatar(
                      radius: 12,
                      backgroundColor: PosBrand.plum,
                      child: Text(
                        '${i + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    title: Text(
                      order.customerName.isEmpty
                          ? order.shownId
                          : order.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      [
                        order.shownId,
                        if (order.hasSlot)
                          labels.slotWindow(order.slotStart, order.slotEnd),
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: ReorderableDragStartListener(
                      index: i,
                      child: const Padding(
                        padding: EdgeInsets.all(8),
                        child: Icon(Icons.drag_handle),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 16, 0),
                child: Text(
                  _error!,
                  key: const ValueKey('courier-reorder-error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 16, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (widget.manualOrder)
                    TextButton(
                      key: const ValueKey('courier-reorder-reset'),
                      onPressed: _busy ? null : _reset,
                      child: Text(labels.backToAutomatic),
                    ),
                  TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: Text(labels.cancel),
                  ),
                  FilledButton(
                    key: const ValueKey('courier-reorder-save'),
                    onPressed: (_busy || !_changed) ? null : _save,
                    child: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(labels.saveOrder),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the reorder sheet and returns what happened (null = dismissed).
Future<CourierReorderResult?> showCourierReorderSheet(
  BuildContext context, {
  required CourierPosition courier,
}) {
  final orders = courier.ordersInRouteOrder;
  final manual =
      (courier.routeSummary?.manualOrder ?? false) ||
      orders.any((o) => o.manual);
  return showModalBottomSheet<CourierReorderResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => CourierReorderSheet(
      courier: courier,
      orders: orders,
      manualOrder: manual,
    ),
  );
}
