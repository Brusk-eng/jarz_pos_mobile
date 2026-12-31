import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    final splits = splitFactoryHolds(orders).values;
    final names = {for (final o in orders) o.customer}.join(ar ? '، ' : ', ');
    final kept = trimQty(splits.fold(0.0, (s, l) => s + l.kept));
    final sent = splits.fold(0.0, (s, l) => s + l.max - l.kept);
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

  /// Jars to keep, by [factoryHoldKey], not saved yet.
  final Map<String, double> _edits = {};

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await ref
        .read(factoryOrderHoldsProvider.notifier)
        .save(_edits);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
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
    final splits = splitFactoryHolds(orders, _edits);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          Text(
            ar
                ? 'كام يفضل في المصنع وكام يروح للفروع؟'
                : 'How many stay and how many go to the branches?',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            ar
                ? 'حدد عدد البرطمانات اللي تفضل للطلب، والباقي يروح للفروع. اللي ينقص الطلب ياخده من الإنتاج الجاي، وبيتحجز له تلقائيًا.'
                : 'Set how many jars to keep for the order; the rest can go to the branches. What the order is missing comes from the next batch, which is held for it automatically.',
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
              _HoldLine(
                key: ValueKey('hold-${order.invoice}-${line.itemCode}'),
                line: line,
                split: splits[factoryHoldKey(order, line)]!,
                onChanged: _saving
                    ? null
                    : (v) => setState(
                        () => _edits[factoryHoldKey(order, line)] = v,
                      ),
              ),
            const Divider(),
          ],
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _saving || _edits.isEmpty ? null : _save,
            child: Text(ar ? 'حفظ' : 'Save'),
          ),
        ],
      ),
    );
  }
}

/// One flavour: how many jars stay for the order, and what that leaves.
class _HoldLine extends StatefulWidget {
  const _HoldLine({
    super.key,
    required this.line,
    required this.split,
    required this.onChanged,
  });

  final FactoryHoldLine line;
  final FactoryHoldSplit split;
  final ValueChanged<double>? onChanged;

  @override
  State<_HoldLine> createState() => _HoldLineState();
}

class _HoldLineState extends State<_HoldLine> {
  late final _text = TextEditingController(text: trimQty(widget.split.kept));
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    // An empty or too large number goes back to what is really kept.
    _focus.addListener(() {
      if (!_focus.hasFocus) _show(widget.split.kept);
    });
  }

  @override
  void didUpdateWidget(_HoldLine old) {
    super.didUpdateWidget(old);
    // Never rewrite the box while someone is typing in it.
    if (!_focus.hasFocus) _show(widget.split.kept);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _show(double kept) {
    final text = trimQty(kept);
    if (_text.text != text) _text.text = text;
  }

  void _step(double by) {
    final next = (widget.split.kept + by).clamp(0.0, widget.split.max);
    _show(next);
    widget.onChanged!(next);
  }

  void _typed(String text) {
    final value = double.tryParse(text);
    if (value == null) return;
    final kept = value.clamp(0.0, widget.split.max);
    if (kept != value) _show(kept);
    widget.onChanged!(kept);
  }

  @override
  Widget build(BuildContext context) {
    final ar = _isAr(context);
    final theme = Theme.of(context);
    final line = widget.line;
    final split = widget.split;
    final on = widget.onChanged != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(line.itemName),
          Text(
            ar
                ? 'الطلب ${trimQty(line.qty)} · في المصنع ${trimQty(line.atFactory)}'
                : 'Needs ${trimQty(line.qty)} · factory has ${trimQty(line.atFactory)}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(ar ? 'يفضل' : 'Keep'),
              IconButton(
                tooltip: ar ? 'أقل' : 'Fewer',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: on && split.kept > 0 ? () => _step(-1) : null,
              ),
              SizedBox(
                width: 56,
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  enabled: on && split.max > 0,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [_WholeNumber()],
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                  onChanged: _typed,
                ),
              ),
              IconButton(
                tooltip: ar ? 'أكتر' : 'More',
                icon: const Icon(Icons.add_circle_outline),
                onPressed: on && split.kept < split.max ? () => _step(1) : null,
              ),
              Expanded(
                child: Text(
                  ar
                      ? 'للفروع ${trimQty(split.toBranches)}'
                      : 'To branches ${trimQty(split.toBranches)}',
                  textAlign: TextAlign.end,
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Digits only, with an Arabic keyboard's ٠-٩ and ۰-۹ turned into 0-9.
class _WholeNumber extends TextInputFormatter {
  const _WholeNumber();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = StringBuffer();
    for (final c in newValue.text.runes) {
      if (c >= 0x30 && c <= 0x39) digits.writeCharCode(c);
      if (c >= 0x660 && c <= 0x669) digits.write(c - 0x660);
      if (c >= 0x6F0 && c <= 0x6F9) digits.write(c - 0x6F0);
    }
    final text = digits.toString();
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
