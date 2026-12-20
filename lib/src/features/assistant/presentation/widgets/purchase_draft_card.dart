import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../purchase/data/purchase_service.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_owner_loan_choices.dart';
import 'assistant_pickers.dart';

/// Editable purchase-invoice draft. Confirm stays disabled (the parent reads
/// [PurchaseDraft.isComplete]) until a supplier and every line's item are set.
class PurchaseDraftCard extends ConsumerStatefulWidget {
  const PurchaseDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
    this.ownerLoanOptions = const [],
  });

  final PurchaseDraft draft;
  final ValueChanged<PurchaseDraft> onChanged;
  final bool enabled;

  /// `bootstrap.owner_loan_options`: empty unless the user may record them.
  final List<AssistantOwnerLoanOption> ownerLoanOptions;

  @override
  ConsumerState<PurchaseDraftCard> createState() => _PurchaseDraftCardState();
}

class _PurchaseDraftCardState extends ConsumerState<PurchaseDraftCard> {
  /// item_code -> units the item can be bought in (stock unit first).
  final Map<String, List<String>> _uoms = {};
  final Set<String> _loading = {};

  @override
  void initState() {
    super.initState();
    for (final line in widget.draft.lines) {
      if (line.isMatched) _loadUoms(line.itemCode!);
    }
  }

  Future<void> _loadUoms(String itemCode) async {
    if (_uoms.containsKey(itemCode) || _loading.contains(itemCode)) return;
    _loading.add(itemCode);
    try {
      final detail = await ref
          .read(purchaseServiceProvider)
          .getItemDetails(itemCode);
      final units = <String>[];
      final stock = (detail['stock_uom'] ?? '').toString().trim();
      if (stock.isNotEmpty) units.add(stock);
      final rows = detail['uoms'];
      if (rows is List) {
        for (final row in rows) {
          if (row is Map) {
            final uom = (row['uom'] ?? '').toString().trim();
            if (uom.isNotEmpty && !units.contains(uom)) units.add(uom);
          }
        }
      }
      if (!mounted) return;
      setState(() => _uoms[itemCode] = units);
    } catch (_) {
      // The dropdown falls back to the line's own unit.
    } finally {
      _loading.remove(itemCode);
    }
  }

  PurchaseDraft get _draft => widget.draft;

  void _emit(PurchaseDraft next) => widget.onChanged(next);

  void _replaceLine(PurchaseDraftLine line) {
    _emit(
      _draft.copyWith(
        lines: [for (final l in _draft.lines) l.id == line.id ? line : l],
      ),
    );
  }

  Future<void> _pickSupplier() async {
    final pick = await showAssistantSupplierPicker(
      context,
      initialQuery: _draft.supplier == null && !_draft.supplierNew
          ? _draft.supplierText
          : null,
      newSupplierName: _draft.supplierText,
    );
    if (pick == null || !mounted) return;
    if (pick.isNewSupplier) {
      _emit(
        _draft.copyWith(
          clearSupplier: true,
          supplierNew: true,
          supplierText: pick.name,
        ),
      );
      return;
    }
    _emit(
      _draft.copyWith(
        supplier: pick.code,
        supplierName: pick.name,
        supplierNew: false,
      ),
    );
  }

  Future<void> _pickItem(PurchaseDraftLine line) async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.purchaseInvoice,
      initialQuery: line.isMatched ? null : line.sourceText,
    );
    if (pick == null || !mounted) return;
    final current = _draft.lines.firstWhere(
      (l) => l.id == line.id,
      orElse: () => line,
    );
    final sameItem = pick.code == current.itemCode;
    _replaceLine(
      current.copyWith(
        itemCode: pick.code,
        itemName: pick.name,
        uom: sameItem ? current.uom : (pick.uom ?? current.uom),
        confidence: AssistantConfidence.high,
      ),
    );
    _loadUoms(pick.code);
  }

  Future<void> _addLine() async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.purchaseInvoice,
    );
    if (pick == null || !mounted) return;
    _emit(
      _draft.copyWith(
        lines: [
          ..._draft.lines,
          PurchaseDraftLine(
            itemCode: pick.code,
            itemName: pick.name,
            qty: 1,
            uom: pick.uom,
            confidence: AssistantConfidence.high,
          ),
        ],
      ),
    );
    _loadUoms(pick.code);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final draft = _draft;
    final enabled = widget.enabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.receipt_long_outlined,
          title: l10n.assistantPurchaseTitle,
        ),
        if (draft.supplierNew && draft.supplier == null)
          Row(
            children: [
              Expanded(
                child: AssistantTextField(
                  key: const ValueKey('pi-new-supplier-name'),
                  label: assistantText(context, 'New supplier', 'مورد جديد'),
                  value: draft.supplierText,
                  enabled: enabled,
                  onChanged: (v) => _emit(draft.copyWith(supplierText: v)),
                ),
              ),
              IconButton(
                key: const ValueKey('pi-change-supplier'),
                tooltip: l10n.assistantSupplierPick,
                icon: const Icon(Icons.search),
                onPressed: enabled ? _pickSupplier : null,
              ),
            ],
          )
        else
          AssistantPickTile(
            label: l10n.assistantSupplierLabel,
            value: draft.supplier == null
                ? null
                : (draft.supplierName ?? draft.supplier),
            placeholder: l10n.assistantSupplierPick,
            heard: draft.supplierText,
            enabled: enabled,
            onTap: _pickSupplier,
          ),
        if (draft.supplierFromAlias && draft.supplier != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              assistantText(
                context,
                'From a learned name',
                'من اسم تعلّمته سابقاً',
              ),
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (draft.possibleDuplicate != null) _buildDuplicate(context),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: AssistantTextField(
                key: const ValueKey('pi-bill-no'),
                label: l10n.assistantBillNoLabel,
                value: draft.billNo,
                enabled: enabled,
                onChanged: (v) => _emit(draft.copyWith(billNo: v.trim())),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AssistantDateField(
                label: l10n.assistantBillDateLabel,
                value: draft.billDate,
                enabled: enabled,
                onChanged: (v) => _emit(draft.copyWith(billDate: v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        AssistantDateField(
          label: l10n.assistantPostingDateLabel,
          value: draft.postingDate,
          enabled: enabled,
          onChanged: (v) => _emit(draft.copyWith(postingDate: v)),
        ),
        const SizedBox(height: 4),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.assistantPaidLabel),
          value: draft.isPaid,
          onChanged: !enabled
              ? null
              : (v) => _emit(draft.copyWith(isPaid: v, clearPaymentOption: !v)),
        ),
        if (draft.isPaid) ...[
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
                    if (sel.isEmpty) {
                      _emit(draft.copyWith(clearPaymentOption: true));
                    } else {
                      _emit(draft.copyWith(paymentOption: sel.first));
                    }
                  },
          ),
          AssistantOwnerLoanChoices(
            options: widget.ownerLoanOptions,
            selected: draft.paymentOption,
            enabled: enabled,
            onChanged: (v) => _emit(
              v == null
                  ? draft.copyWith(clearPaymentOption: true)
                  : draft.copyWith(paymentOption: v),
            ),
          ),
          if (draft.paymentOption == null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l10n.assistantPayChoose,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: kAssistantWarnColor,
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 8),
        Text(l10n.commonItemsLabel, style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (draft.lines.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              l10n.assistantNoLines,
              style: theme.textTheme.bodySmall?.copyWith(
                color: kAssistantWarnColor,
              ),
            ),
          ),
        for (final line in draft.lines) _buildLine(context, line),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: enabled ? _addLine : null,
            icon: const Icon(Icons.add),
            label: Text(l10n.assistantAddLine),
          ),
        ),
        const Divider(),
        _TotalsBlock(draft: draft),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('pi-remarks'),
          label: l10n.assistantRemarksLabel,
          value: draft.remarks,
          maxLines: 3,
          enabled: enabled,
          onChanged: (v) => _emit(draft.copyWith(remarks: v)),
        ),
      ],
    );
  }

  Widget _buildDuplicate(BuildContext context) {
    final dup = _draft.possibleDuplicate!;
    final parts = <String>[
      dup.name,
      if (dup.postingDate != null) dup.postingDate!,
      if (dup.grandTotal != null) assistantFormatMoney(dup.grandTotal!),
    ];
    return _AmberBox(
      margin: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            assistantText(
              context,
              'Looks already entered: ${parts.join(', ')}',
              'يبدو مُدخلاً من قبل: ${parts.join('، ')}',
            ),
          ),
          CheckboxListTile(
            key: const ValueKey('pi-allow-duplicate'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              assistantText(
                context,
                'Not a duplicate, add anyway',
                'ليست مكررة، أضفها',
              ),
            ),
            value: _draft.allowDuplicate,
            onChanged: !widget.enabled
                ? null
                : (v) => _emit(_draft.copyWith(allowDuplicate: v ?? false)),
          ),
        ],
      ),
    );
  }

  Widget _buildLine(BuildContext context, PurchaseDraftLine line) {
    final l10n = context.l10n;
    final enabled = widget.enabled;
    final warn = !line.isMatched || line.isLowConfidence;
    final units = <String>[...(_uoms[line.itemCode] ?? line.units.optionNames)];
    if (line.uom != null && !units.contains(line.uom)) {
      units.insert(0, line.uom!);
    }
    return AssistantLineCard(
      key: ValueKey('pl-${line.id}'),
      warn: warn,
      enabled: enabled,
      onDelete: () => _emit(
        _draft.copyWith(
          lines: [
            for (final l in _draft.lines)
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
            value: line.isMatched ? (line.itemName ?? line.itemCode) : null,
            placeholder: l10n.assistantPickItem,
            heard: line.sourceText,
            warn: line.isLowConfidence,
            enabled: enabled,
            onTap: () => _pickItem(line),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: AssistantNumberField(
                  key: ValueKey('pl-qty-${line.id}'),
                  label: l10n.assistantQtyLabel,
                  value: line.qty,
                  highlight: line.qty <= 0,
                  enabled: enabled,
                  onChanged: (v) => _replaceLine(
                    _current(line).copyWith(qty: v, clearEntered: true),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: units.isEmpty
                    ? InputDecorator(
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: l10n.assistantUomLabel,
                          border: const OutlineInputBorder(),
                        ),
                        child: const Text('—'),
                      )
                    : DropdownButtonFormField<String>(
                        key: ValueKey(
                          'pl-uom-${line.id}-${line.itemCode}-${units.length}',
                        ),
                        initialValue: line.uom ?? units.first,
                        isExpanded: true,
                        isDense: true,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: l10n.assistantUomLabel,
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          for (final u in units)
                            DropdownMenuItem(
                              value: u,
                              child: Text(u, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: !enabled
                            ? null
                            : (v) {
                                if (v != null) {
                                  _replaceLine(
                                    _current(
                                      line,
                                    ).copyWith(uom: v, clearEntered: true),
                                  );
                                }
                              },
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: AssistantNumberField(
                  key: ValueKey('pl-rate-${line.id}'),
                  label: l10n.assistantRateLabel,
                  value: line.rate,
                  enabled: enabled,
                  onChanged: (v) =>
                      _replaceLine(_current(line).copyWith(rate: v)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            l10n.assistantLineAmount(assistantFormatMoney(line.amount)),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (line.hasEnteredNote)
            Text(
              '${assistantFormatQty(line.enteredQty!)} ${line.enteredUom}'
              ' = ${assistantFormatQty(line.qty)} ${line.uom ?? ''}',
              key: ValueKey('pl-entered-${line.id}'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (_showVat) _buildVat(context, line),
          if (line.priceFar) _buildPriceFar(context, line),
        ],
      ),
    );
  }

  bool get _showVat =>
      _draft.vat == PurchaseDraft.vatYes ||
      _draft.lines.any((l) => l.vat.isNotEmpty);

  Widget _buildVat(BuildContext context, PurchaseDraftLine line) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Text(
            assistantText(context, 'VAT', 'ضريبة'),
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SegmentedButton<String>(
              key: ValueKey('pl-vat-${line.id}'),
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              segments: [
                ButtonSegment(
                  value: '',
                  label: Text(assistantText(context, 'Bill', 'الفاتورة')),
                ),
                const ButtonSegment(
                  value: PurchaseDraft.vatYes,
                  label: Text('14%'),
                ),
                const ButtonSegment(
                  value: PurchaseDraft.vatNone,
                  label: Text('0%'),
                ),
              ],
              selected: {line.vat},
              onSelectionChanged: !widget.enabled
                  ? null
                  : (sel) =>
                        _replaceLine(_current(line).copyWith(vat: sel.first)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPriceFar(BuildContext context, PurchaseDraftLine line) {
    final ratio = line.priceRatio;
    final times = ratio == null ? '' : '${assistantFormatQty(ratio)}x ';
    return _AmberBox(
      margin: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            assistantText(
              context,
              '$times'
                  'the last price — check unit/qty',
              '$times'
                  'سعر آخر مرة — راجع الوحدة والكمية',
            ),
            style: const TextStyle(color: Color(0xFFB3261E)),
          ),
          CheckboxListTile(
            key: ValueKey('pl-price-ok-${line.id}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              assistantText(context, 'The price is right', 'السعر صحيح'),
            ),
            value: line.priceChecked,
            onChanged: !widget.enabled
                ? null
                : (v) => _replaceLine(
                    _current(line).copyWith(priceChecked: v ?? false),
                  ),
          ),
        ],
      ),
    );
  }

  /// The latest copy of [line] (the closure may hold a stale one).
  PurchaseDraftLine _current(PurchaseDraftLine line) =>
      _draft.lines.firstWhere((l) => l.id == line.id, orElse: () => line);
}

class _AmberBox extends StatelessWidget {
  const _AmberBox({required this.child, this.margin});

  final Widget child;
  final EdgeInsets? margin;

  @override
  Widget build(BuildContext context) => Container(
    margin: margin,
    decoration: BoxDecoration(
      color: kAssistantWarnFill,
      border: Border.all(color: kAssistantWarnColor),
      borderRadius: BorderRadius.circular(6),
    ),
    // Own Material so the checkbox tile's ink is not hidden by the fill.
    child: Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
        child: child,
      ),
    ),
  );
}

class _TotalsBlock extends StatelessWidget {
  const _TotalsBlock({required this.draft});

  final PurchaseDraft draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.assistantComputedTotal(assistantFormatMoney(draft.linesTotal)),
          style: theme.textTheme.titleSmall,
        ),
        if (draft.discount > 0)
          Text(
            l10n.posCartItemDiscountAmountApplied(
              assistantFormatMoney(draft.discount),
            ),
            style: theme.textTheme.bodyMedium,
          ),
        if (draft.vat == PurchaseDraft.vatNone)
          Text(l10n.purchaseTaxesNone, style: theme.textTheme.bodyMedium)
        else if (draft.vat == PurchaseDraft.vatYes)
          Text(
            l10n.partnerSettlementVatLabel,
            style: theme.textTheme.bodyMedium,
          ),
        if (draft.totalOnDocument != null)
          Text(
            l10n.assistantDocumentTotal(
              assistantFormatMoney(draft.totalOnDocument!),
            ),
            style: theme.textTheme.bodyMedium,
          ),
        if (draft.totalMismatch)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: kAssistantWarnFill,
              border: Border.all(color: kAssistantWarnColor),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: kAssistantWarnColor,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(l10n.assistantTotalMismatch)),
              ],
            ),
          ),
      ],
    );
  }
}
