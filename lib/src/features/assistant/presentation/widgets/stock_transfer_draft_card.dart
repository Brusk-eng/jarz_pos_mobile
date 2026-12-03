import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../purchase/data/purchase_service.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_pickers.dart';
import 'assistant_uom_field.dart';

/// Editable stock transfer ("sent 20 mango to Dokki"): from and to come from
/// `bootstrap.transfer`. More than the source holds only warns.
class StockTransferDraftCard extends ConsumerStatefulWidget {
  const StockTransferDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    required this.options,
    this.enabled = true,
  });

  final StockTransferDraft draft;
  final ValueChanged<StockTransferDraft> onChanged;
  final AssistantTransferOptions options;
  final bool enabled;

  @override
  ConsumerState<StockTransferDraftCard> createState() =>
      _StockTransferDraftCardState();
}

class _StockTransferDraftCardState
    extends ConsumerState<StockTransferDraftCard> {
  final Map<String, List<String>> _uoms = {};
  final Set<String> _loading = {};

  @override
  void initState() {
    super.initState();
    for (final line in widget.draft.lines) {
      if (line.isMatched) _loadUoms(line.itemCode!);
    }
  }

  Future<void> _loadUoms(String code) async {
    if (_uoms.containsKey(code) || !_loading.add(code)) return;
    final units = await loadAssistantItemUoms(
      ref.read(purchaseServiceProvider),
      code,
    );
    _loading.remove(code);
    if (!mounted || units.isEmpty) return;
    setState(() => _uoms[code] = units);
  }

  StockTransferDraft get _draft => widget.draft;

  StockTransferLine _current(StockTransferLine line) =>
      _draft.lines.firstWhere((l) => l.id == line.id, orElse: () => line);

  void _replaceLine(StockTransferLine line) {
    widget.onChanged(
      _draft.copyWith(
        lines: [for (final l in _draft.lines) l.id == line.id ? line : l],
      ),
    );
  }

  Future<void> _pickItem(StockTransferLine line) async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.stockTransfer,
      initialQuery: line.isMatched ? null : line.sourceText,
    );
    if (pick == null || !mounted) return;
    if (pick.uoms.isNotEmpty) _uoms[pick.code] = pick.uoms;
    _replaceLine(_current(line).withItem(pick.code, pick.name, uom: pick.uom));
    _loadUoms(pick.code);
  }

  Future<void> _addLine() async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.stockTransfer,
    );
    if (pick == null || !mounted) return;
    if (pick.uoms.isNotEmpty) _uoms[pick.code] = pick.uoms;
    widget.onChanged(
      _draft.copyWith(
        lines: [
          ..._draft.lines,
          StockTransferLine(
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

  /// The dropdown entries: the user's options plus the draft's own value when
  /// it is not among them (so a server-chosen warehouse still shows).
  List<AssistantWarehouseOption> _withCurrent(
    List<AssistantWarehouseOption> options,
    String? value,
    String? label,
  ) {
    if (value == null || options.any((o) => o.warehouse == value)) {
      return options;
    }
    return [
      AssistantWarehouseOption(warehouse: value, label: label ?? value),
      ...options,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final draft = _draft;
    final enabled = widget.enabled;
    final from = _withCurrent(widget.options.from, draft.fromWarehouse, null);
    final to = _withCurrent(
      widget.options.to,
      draft.toWarehouse,
      draft.toLabel,
    );
    final missingFrom = draft.fromWarehouse == null;
    final missingTo = draft.toWarehouse == null || draft.sameWarehouse;

    DropdownButtonFormField<String> dropdown({
      required String keyName,
      required String label,
      required List<AssistantWarehouseOption> options,
      required String? value,
      required bool warn,
      required void Function(AssistantWarehouseOption) onPick,
    }) {
      return DropdownButtonFormField<String>(
        key: ValueKey('$keyName-$value-${options.length}'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          border: const OutlineInputBorder(),
          filled: warn,
          fillColor: warn ? kAssistantWarnFill : null,
        ),
        items: [
          for (final o in options)
            DropdownMenuItem(
              value: o.warehouse,
              child: Text(o.label, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: !enabled
            ? null
            : (v) {
                final picked = options
                    .where((o) => o.warehouse == v)
                    .firstOrNull;
                if (picked != null) onPick(picked);
              },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.local_shipping_outlined,
          title: l10n.assistantTransferTitle,
        ),
        dropdown(
          keyName: 'st-from',
          label: l10n.assistantFromWarehouse,
          options: from,
          value: draft.fromWarehouse,
          warn: missingFrom,
          onPick: (o) => widget.onChanged(draft.withFrom(o.warehouse)),
        ),
        const SizedBox(height: 12),
        dropdown(
          keyName: 'st-to',
          label: l10n.assistantToWarehouse,
          options: to,
          value: draft.toWarehouse,
          warn: missingTo,
          onPick: (o) => widget.onChanged(draft.withTo(o.warehouse, o.label)),
        ),
        if (draft.sameWarehouse)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.assistantTransferSame,
              style: theme.textTheme.bodySmall?.copyWith(
                color: kAssistantWarnColor,
              ),
            ),
          ),
        const SizedBox(height: 12),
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
        for (final line in draft.lines)
          AssistantLineCard(
            key: ValueKey('st-${line.id}'),
            warn:
                !line.isMatched ||
                line.isLowConfidence ||
                line.exceedsAvailable,
            enabled: enabled,
            onDelete: () => widget.onChanged(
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
                  value: line.isMatched
                      ? (line.itemName ?? line.itemCode)
                      : null,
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
                        key: ValueKey('st-qty-${line.id}'),
                        label: l10n.assistantQtyLabel,
                        value: line.qty,
                        highlight: line.qty <= 0 || line.exceedsAvailable,
                        enabled: enabled,
                        onChanged: (v) =>
                            _replaceLine(_current(line).copyWith(qty: v)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AssistantUomField(
                        value: line.uom,
                        units: _uoms[line.itemCode] ??
                            line.units.optionNames,
                        enabled: enabled,
                        onChanged: (v) =>
                            _replaceLine(_current(line).copyWith(uom: v)),
                      ),
                    ),
                  ],
                ),
                if (line.availableQty != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      l10n.assistantAvailableQty(
                        '${assistantFormatQty(line.availableQty!)}'
                        '${line.availableUom == null ? '' : ' ${line.availableUom}'}',
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                if (line.exceedsAvailable)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: kAssistantWarnColor,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            l10n.assistantQtyOverAvailable,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: kAssistantWarnColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: enabled ? _addLine : null,
            icon: const Icon(Icons.add),
            label: Text(l10n.assistantAddLine),
          ),
        ),
      ],
    );
  }
}
