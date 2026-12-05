import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_owner_loan_choices.dart';
import 'assistant_pickers.dart';

/// Editable supplier payment ("paid Milkana 5000 by InstaPay"). The invoices
/// the money would settle (oldest first) are read-only; their split follows
/// the amount on the card, and the server checks them again on confirm.
class SupplierPaymentDraftCard extends StatelessWidget {
  const SupplierPaymentDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
    this.ownerLoanOptions = const [],
  });

  final SupplierPaymentDraft draft;
  final ValueChanged<SupplierPaymentDraft> onChanged;
  final bool enabled;

  /// `bootstrap.owner_loan_options`: empty unless the user may record them.
  final List<AssistantOwnerLoanOption> ownerLoanOptions;

  Future<void> _pickSupplier(BuildContext context) async {
    final pick = await showAssistantSupplierPicker(
      context,
      initialQuery: draft.supplier == null ? draft.supplierText : null,
    );
    if (pick == null) return;
    if (pick.code == draft.supplier) return;
    onChanged(draft.withSupplier(pick.code, pick.name));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final warnStyle = theme.textTheme.bodySmall?.copyWith(
      color: kAssistantWarnColor,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.payments_outlined,
          title: l10n.assistantSupplierPayTitle,
        ),
        AssistantPickTile(
          label: l10n.assistantSupplierLabel,
          value: draft.supplier == null
              ? null
              : (draft.supplierName ?? draft.supplier),
          placeholder: l10n.assistantSupplierPick,
          heard: draft.supplierText,
          enabled: enabled,
          onTap: () => _pickSupplier(context),
        ),
        const SizedBox(height: 12),
        AssistantNumberField(
          key: const ValueKey('sp-amount'),
          label: l10n.assistantAmountLabel,
          value: draft.amount,
          highlight: draft.amount <= 0 || draft.exceedsOutstanding,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.withAmount(v)),
        ),
        if (draft.outstandingTotal != null) ...[
          const SizedBox(height: 4),
          Text(
            l10n.assistantOutstandingTotal(
              assistantFormatMoney(draft.outstandingTotal!),
            ),
            style: theme.textTheme.bodySmall,
          ),
        ],
        if (draft.exceedsOutstanding)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.assistantAmountExceedsOutstanding(
                assistantFormatMoney(draft.outstandingTotal!),
              ),
              style: warnStyle,
            ),
          ),
        if (draft.hasNothingOutstanding)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(l10n.assistantNoOutstanding, style: warnStyle),
          ),
        const SizedBox(height: 12),
        SegmentedButton<String>(
          emptySelectionAllowed: true,
          segments: [
            ButtonSegment(
              value: PurchaseDraft.paymentCash,
              label: Text(l10n.assistantPayCash),
              icon: const Icon(Icons.payments_outlined),
            ),
            ButtonSegment(
              value: PurchaseDraft.paymentInstapay,
              label: Text(l10n.assistantPayInstapay),
              icon: const Icon(Icons.phone_android),
            ),
          ],
          selected: {
            if (draft.paymentOption != null &&
                !PurchaseDraft.isOwnerLoanOption(draft.paymentOption))
              draft.paymentOption!,
          },
          onSelectionChanged: !enabled
              ? null
              : (sel) {
                  if (sel.isNotEmpty) {
                    onChanged(draft.copyWith(paymentOption: sel.first));
                  }
                },
        ),
        AssistantOwnerLoanChoices(
          options: ownerLoanOptions,
          selected: draft.paymentOption,
          enabled: enabled,
          // A supplier payment always needs a method, so tapping the chosen
          // option again keeps it (the card has no "none" state to return to).
          onChanged: (v) {
            if (v != null) onChanged(draft.copyWith(paymentOption: v));
          },
        ),
        if (draft.paymentOption == null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(l10n.assistantPayChoose, style: warnStyle),
          ),
        const SizedBox(height: 12),
        AssistantDateField(
          label: l10n.assistantPostingDateLabel,
          value: draft.postingDate,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(postingDate: v)),
        ),
        const SizedBox(height: 12),
        Text(
          l10n.assistantOutstandingInvoices,
          style: theme.textTheme.titleSmall,
        ),
        const SizedBox(height: 6),
        if (draft.invoices.isEmpty)
          Text(
            draft.outstandingTotal == null
                ? l10n.assistantInvoicesCheckedOnConfirm
                : l10n.assistantNoOutstanding,
            style: theme.textTheme.bodySmall,
          )
        else
          _InvoiceTable(invoices: draft.invoices),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('sp-remarks'),
          label: l10n.assistantRemarksLabel,
          value: draft.remarks,
          maxLines: 3,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(remarks: v)),
        ),
      ],
    );
  }
}

class _InvoiceTable extends StatelessWidget {
  const _InvoiceTable({required this.invoices});

  final List<SupplierPaymentInvoice> invoices;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final head = theme.textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    Widget cell(String text, {TextStyle? style, bool ltr = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Text(
        text,
        style: style,
        textDirection: ltr ? TextDirection.ltr : null,
        textAlign: TextAlign.start,
      ),
    );
    return Table(
      key: const ValueKey('sp-invoices'),
      columnWidths: const {
        0: FlexColumnWidth(3),
        1: FlexColumnWidth(2),
        2: FlexColumnWidth(2),
      },
      border: TableBorder(
        horizontalInside: BorderSide(color: theme.dividerColor),
      ),
      children: [
        TableRow(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
          ),
          children: [
            cell(l10n.assistantInvoiceCol, style: head),
            cell(l10n.assistantOutstandingCol, style: head),
            cell(l10n.assistantPayingCol, style: head),
          ],
        ),
        for (final inv in invoices)
          TableRow(
            children: [
              cell(
                [
                  if (inv.billNo != null) inv.billNo!,
                  if (inv.postingDate != null) inv.postingDate!,
                ].join(' · ').ifEmpty(inv.name),
                ltr: true,
              ),
              cell(assistantFormatMoney(inv.outstanding), ltr: true),
              cell(
                assistantFormatMoney(inv.allocated),
                ltr: true,
                style: inv.allocated > 0
                    ? const TextStyle(fontWeight: FontWeight.w700)
                    : null,
              ),
            ],
          ),
      ],
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
