import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_pickers.dart';
import 'assistant_ref_picker.dart';

/// A phone / B2B order: the customer, the lines (prices come from the branch's
/// price list and are read-only), when it goes out and how it is paid.
class SalesOrderDraftCard extends StatelessWidget {
  const SalesOrderDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
    this.profiles = const [],
  });

  /// The branches this user may ring a phone order up on.
  final List<String> profiles;

  final SalesOrderDraft draft;
  final ValueChanged<SalesOrderDraft> onChanged;
  final bool enabled;

  static final DateFormat _wire = DateFormat('yyyy-MM-dd HH:mm:ss');
  static final DateFormat _shown = DateFormat('yyyy-MM-dd HH:mm');

  void _replaceLine(SalesOrderLine line) {
    onChanged(
      draft.copyWith(
        lines: [for (final l in draft.lines) l.id == line.id ? line : l],
      ),
    );
  }

  Future<void> _pickCustomer(BuildContext context) async {
    final hit = await showAssistantRefPicker(
      context,
      kind: AssistantRefKind.customer,
      title: context.l10n.assistantPickCustomer,
      initialQuery: draft.customer == null ? draft.customerText : null,
    );
    if (hit == null) return;
    // A shared "Doctype::name" value keeps only the name.
    final sep = hit.value.indexOf('::');
    final name = sep >= 0 ? hit.value.substring(sep + 2) : hit.value;
    onChanged(draft.copyWith(customer: name, customerLabel: hit.label));
  }

  Future<void> _pickItem(BuildContext context, SalesOrderLine line) async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.salesOrder,
      posProfile: draft.posProfile,
      initialQuery: line.isMatched ? null : line.sourceText,
    );
    if (pick == null) return;
    _replaceLine(line.withItem(pick.code, pick.name, rate: pick.rate));
  }

  Future<void> _addLine(BuildContext context) async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.salesOrder,
      posProfile: draft.posProfile,
    );
    if (pick == null) return;
    onChanged(
      draft.copyWith(
        lines: [
          ...draft.lines,
          SalesOrderLine(
            itemCode: pick.code,
            itemName: pick.name,
            qty: 1,
            rate: pick.rate,
            confidence: AssistantConfidence.high,
          ),
        ],
      ),
    );
  }

  Future<void> _pickWhen(BuildContext context) async {
    final now = DateTime.now();
    final parsed = draft.deliveryDatetime == null
        ? null
        : DateTime.tryParse(draft.deliveryDatetime!);
    final current = parsed ?? now;
    final date = await showDatePicker(
      context: context,
      initialDate: current.isBefore(now) ? now : current,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null) return;
    final picked =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    onChanged(draft.copyWith(deliveryDatetime: _wire.format(picked)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final warn = theme.textTheme.bodySmall?.copyWith(color: kAssistantWarnColor);
    final when = draft.deliveryDatetime == null
        ? null
        : DateTime.tryParse(draft.deliveryDatetime!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.receipt_long_outlined,
          title: l10n.assistantSalesOrderTitle,
        ),
        if (profiles.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButtonFormField<String>(
              key: ValueKey('so-profile-${draft.posProfile}'),
              initialValue: profiles.contains(draft.posProfile)
                  ? draft.posProfile
                  : null,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                labelText: l10n.assistantBranchLabel,
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final p in profiles)
                  DropdownMenuItem(value: p, child: Text(p)),
              ],
              onChanged: !enabled
                  ? null
                  : (v) {
                      if (v != null && v != draft.posProfile) {
                        onChanged(draft.withProfile(v));
                      }
                    },
            ),
          ),
        AssistantPickTile(
          key: const ValueKey('so-customer'),
          label: l10n.assistantCustomerLabel,
          value: draft.customer == null
              ? null
              : (draft.customerLabel ?? draft.customer),
          placeholder: l10n.assistantPickCustomer,
          heard: draft.customerText,
          enabled: enabled,
          onTap: () => _pickCustomer(context),
        ),
        const SizedBox(height: 12),
        Text(l10n.commonItemsLabel, style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (draft.lines.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(l10n.assistantNoLines, style: warn),
          ),
        for (final line in draft.lines)
          AssistantLineCard(
            key: ValueKey('so-line-${line.id}'),
            warn: !line.isMatched || line.isLowConfidence,
            enabled: enabled,
            onDelete: () => onChanged(
              draft.copyWith(
                lines: [
                  for (final l in draft.lines)
                    if (l.id != line.id) l,
                ],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (line.isMatched && line.isLowConfidence)
                  const AssistantCheckBadge(),
                AssistantPickTile(
                  label: l10n.assistantItemLabel,
                  value:
                      line.isMatched ? (line.itemName ?? line.itemCode) : null,
                  placeholder: l10n.assistantPickItem,
                  heard: line.sourceText,
                  warn: line.isLowConfidence,
                  enabled: enabled,
                  onTap: () => _pickItem(context, line),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: AssistantNumberField(
                        key: ValueKey('so-qty-${line.id}'),
                        label: l10n.assistantQtyLabel,
                        value: line.qty,
                        highlight: line.qty <= 0,
                        enabled: enabled,
                        onChanged: (v) {
                          final current = draft.lines.firstWhere(
                            (l) => l.id == line.id,
                            orElse: () => line,
                          );
                          _replaceLine(current.copyWith(qty: v));
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        line.rate == null
                            ? l10n.assistantSalesOrderPricedOnConfirm
                            : '${l10n.assistantRateLabel}: '
                                '${assistantFormatMoney(line.rate!)}',
                        key: ValueKey('so-rate-${line.id}'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('so-add-line'),
            onPressed: enabled ? () => _addLine(context) : null,
            icon: const Icon(Icons.add),
            label: Text(l10n.assistantAddLine),
          ),
        ),
        const SizedBox(height: 4),
        InkWell(
          key: const ValueKey('so-when'),
          onTap: enabled ? () => _pickWhen(context) : null,
          child: InputDecorator(
            decoration: InputDecoration(
              isDense: true,
              labelText: l10n.assistantDeliveryWhen,
              border: const OutlineInputBorder(),
              suffixIcon: const Icon(Icons.schedule, size: 18),
            ),
            child: Text(
              when == null
                  ? (draft.deliveryDatetime ?? '—')
                  : _shown.format(when),
              textDirection: when == null ? null : TextDirection.ltr,
              textAlign: TextAlign.start,
            ),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('so-pickup'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.assistantPickup),
          value: draft.pickup,
          onChanged:
              enabled ? (v) => onChanged(draft.copyWith(pickup: v)) : null,
        ),
        if (!draft.pickup)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: draft.missingAddress
                ? Text(
                    l10n.assistantSalesOrderNoAddress,
                    key: const ValueKey('so-no-address'),
                    style: warn,
                  )
                : Text(
                    '${l10n.assistantSalesOrderAddressLabel}: '
                    '${draft.shippingAddressLabel ?? draft.shippingAddress}',
                    key: const ValueKey('so-address'),
                    style: theme.textTheme.bodySmall,
                  ),
          ),
        Text(
          l10n.assistantPaymentTypeLabel,
          style: theme.textTheme.labelMedium,
        ),
        const SizedBox(height: 4),
        SegmentedButton<String>(
          key: const ValueKey('so-payment'),
          segments: [
            ButtonSegment(
              value: SalesOrderDraft.paymentCash,
              label: Text(l10n.assistantPayCash),
              icon: const Icon(Icons.payments_outlined),
            ),
            ButtonSegment(
              value: SalesOrderDraft.paymentOnline,
              label: Text(l10n.assistantPayOnline),
              icon: const Icon(Icons.credit_card),
            ),
          ],
          selected: {draft.paymentType},
          onSelectionChanged: !enabled
              ? null
              : (sel) {
                  if (sel.isNotEmpty) {
                    onChanged(draft.copyWith(paymentType: sel.first));
                  }
                },
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.assistantOrderTotal,
                style: theme.textTheme.titleSmall,
              ),
            ),
            Text(
              assistantFormatMoney(draft.total),
              key: const ValueKey('so-total'),
              textDirection: TextDirection.ltr,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('so-notes'),
          label: l10n.assistantNoteLabel,
          value: draft.notes,
          maxLines: 3,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(notes: v)),
        ),
      ],
    );
  }
}
