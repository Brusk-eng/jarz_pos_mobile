import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../../../core/localization/user_error_message.dart';
import '../../data/factory_order_holds.dart';
import '../../state/factory_order_holds_provider.dart';
import 'replenishment_format.dart';

// Strings are inline AR/EN on purpose: an ARB change forces a full APK.
bool _isAr(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

/// "MOJ: 26 jars waiting at the factory" above the send table. Hidden when no
/// factory order is waiting, or when the server cannot answer.
class FactoryOrderHoldsBanner extends ConsumerWidget {
  const FactoryOrderHoldsBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders =
        ref.watch(factoryOrderHoldsProvider).valueOrNull ??
        const <FactoryHoldOrder>[];
    if (orders.isEmpty) return const SizedBox.shrink();
    final ar = _isAr(context);
    final lines = [for (final o in orders) ...o.lines];
    double sum(bool keep) =>
        lines.where((l) => l.keep == keep).fold(0.0, (s, l) => s + l.qty);
    final names = {for (final o in orders) o.customer}.join(ar ? '، ' : ', ');
    final kept = trimQty(sum(true));
    final sent = sum(false);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.storefront_outlined),
          title: Text(
            ar ? 'طلبات من المصنع: $names' : 'Factory orders: $names',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            [
              ar ? 'محجوز $kept برطمان' : '$kept jars kept',
              if (sent > 0)
                ar
                    ? '${trimQty(sent)} متاح للفروع'
                    : '${trimQty(sent)} open to the branches',
            ].join(' · '),
          ),
          trailing: Text(ar ? 'اختيار' : 'Choose'),
          onTap: () => showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            showDragHandle: true,
            builder: (_) => const _HoldsSheet(),
          ),
        ),
      ),
    );
  }
}

class _HoldsSheet extends ConsumerStatefulWidget {
  const _HoldsSheet();

  @override
  ConsumerState<_HoldsSheet> createState() => _HoldsSheetState();
}

class _HoldsSheetState extends ConsumerState<_HoldsSheet> {
  bool _saving = false;
  Object? _error;

  Future<void> _set(
    FactoryHoldOrder order,
    FactoryHoldLine line,
    bool keep,
  ) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await ref
        .read(factoryOrderHoldsProvider.notifier)
        .setKeep(order, line, keep);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ar = _isAr(context);
    final theme = Theme.of(context);
    final orders =
        ref.watch(factoryOrderHoldsProvider).valueOrNull ??
        const <FactoryHoldOrder>[];
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(
            ar
                ? 'إيه يفضل في المصنع وإيه يروح للفروع؟'
                : 'What stays and what goes to the branches?',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            ar
                ? 'للفروع: البرطمانات تتبعت دلوقتي، والطلب ياخد من الإنتاج الجاي، وبيتحجز له تلقائيًا.'
                : 'To branches: these jars can be sent now. The order takes the next batch, which is held for it automatically.',
            style: theme.textTheme.bodySmall,
          ),
          SizedBox(
            height: 12,
            child: _saving
                ? const Center(child: LinearProgressIndicator(minHeight: 2))
                : null,
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                context.userErrorMessage(_error),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          for (final order in orders) ...[
            Text(
              [
                order.customer,
                '#${order.orderRef}',
                if (order.deliveryDate != null)
                  DateFormat(
                    'd MMM',
                    ar ? 'ar' : 'en',
                  ).format(order.deliveryDate!),
              ].join(' · '),
              style: theme.textTheme.titleSmall,
            ),
            for (final line in order.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(line.itemName),
                        Text(
                          ar
                              ? 'الطلب ${trimQty(line.qty)} · في المصنع ${trimQty(line.atFactory)}'
                              : 'Needs ${trimQty(line.qty)} · factory has ${trimQty(line.atFactory)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    SegmentedButton<bool>(
                      key: ValueKey('hold-${order.invoice}-${line.itemCode}'),
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                      ),
                      segments: [
                        ButtonSegment(
                          value: true,
                          label: Text(ar ? 'يفضل' : 'Keep'),
                        ),
                        ButtonSegment(
                          value: false,
                          label: Text(ar ? 'للفروع' : 'To branches'),
                        ),
                      ],
                      selected: {line.keep},
                      onSelectionChanged: _saving
                          ? null
                          : (v) => _set(order, line, v.first),
                    ),
                  ],
                ),
              ),
            const Divider(),
          ],
        ],
      ),
    );
  }
}
