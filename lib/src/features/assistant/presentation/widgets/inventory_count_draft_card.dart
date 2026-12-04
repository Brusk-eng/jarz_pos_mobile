import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_pickers.dart';

/// Editable stock-count draft: which branch, and the counted quantity of each
/// item next to what the system holds (read-only).
class InventoryCountDraftCard extends StatelessWidget {
  const InventoryCountDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    required this.posProfiles,
    this.countWarehouses = const [],
    this.enabled = true,
  });

  final InventoryCountDraft draft;
  final ValueChanged<InventoryCountDraft> onChanged;

  /// The user's branches (bootstrap), each with its warehouse.
  final List<AssistantPosProfile> posProfiles;

  /// `bootstrap.count_warehouses` (v5): any warehouse this user may count.
  /// When empty the picker falls back to the user's branches.
  final List<AssistantWarehouseOption> countWarehouses;
  final bool enabled;

  void _replaceLine(InventoryCountDraftLine line) {
    onChanged(
      draft.copyWith(
        lines: [for (final l in draft.lines) l.id == line.id ? line : l],
      ),
    );
  }

  Future<void> _pickItem(
    BuildContext context,
    InventoryCountDraftLine line,
  ) async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.inventoryCount,
      initialQuery: line.isMatched ? null : line.sourceText,
    );
    if (pick == null) return;
    _replaceLine(line.withItem(pick.code, pick.name, uom: pick.uom));
  }

  Future<void> _addLine(BuildContext context) async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.inventoryCount,
    );
    if (pick == null) return;
    onChanged(
      draft.copyWith(
        lines: [
          ...draft.lines,
          InventoryCountDraftLine(
            itemCode: pick.code,
            itemName: pick.name,
            uom: pick.uom,
            confidence: AssistantConfidence.high,
          ),
        ],
      ),
    );
  }

  Widget _warehousePicker(
    String label,
    bool missingWarehouse,
    List<AssistantPosProfile> profiles,
  ) {
    final current = draft.warehouse;
    final options = [
      if (current != null &&
          current.isNotEmpty &&
          !countWarehouses.any((o) => o.warehouse == current))
        AssistantWarehouseOption(warehouse: current, label: current),
      ...countWarehouses,
    ];
    return DropdownButtonFormField<String>(
      key: ValueKey('cnt-wh-$current-${options.length}'),
      initialValue: (current != null && current.isNotEmpty) ? current : null,
      isExpanded: true,
      decoration: InputDecoration(
        isDense: true,
        labelText: label,
        border: const OutlineInputBorder(),
        filled: missingWarehouse,
        fillColor: missingWarehouse ? kAssistantWarnFill : null,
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
              if (v == null) return;
              final p = profiles.where((x) => x.warehouse == v).firstOrNull;
              onChanged(
                p == null
                    ? draft.copyWith(clearPosProfile: true, warehouse: v)
                    : draft.copyWith(posProfile: p.name, warehouse: v),
              );
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final profiles = posProfiles.where((p) => p.warehouse != null).toList();
    final selected = profiles
        .where(
          (p) =>
              p.name == draft.posProfile ||
              (draft.posProfile == null && p.warehouse == draft.warehouse),
        )
        .firstOrNull;
    final missingWarehouse =
        draft.warehouse == null || draft.warehouse!.isEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.inventory_2_outlined,
          title: l10n.assistantCountTitle,
        ),
        if (countWarehouses.isNotEmpty)
          _warehousePicker(
            l10n.assistantWarehouseLabel,
            missingWarehouse,
            profiles,
          )
        else if (profiles.isNotEmpty)
          DropdownButtonFormField<String>(
            key: ValueKey('cnt-branch-${selected?.name}'),
            initialValue: selected?.name,
            isExpanded: true,
            decoration: InputDecoration(
              isDense: true,
              labelText: l10n.assistantBranchLabel,
              border: const OutlineInputBorder(),
              filled: missingWarehouse,
              fillColor: missingWarehouse ? kAssistantWarnFill : null,
            ),
            items: [
              for (final p in profiles)
                DropdownMenuItem(
                  value: p.name,
                  child: Text(p.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: !enabled
                ? null
                : (v) {
                    final p = profiles.where((x) => x.name == v).firstOrNull;
                    if (p == null) return;
                    onChanged(
                      draft.copyWith(
                        posProfile: p.name,
                        warehouse: p.warehouse,
                      ),
                    );
                  },
          ),
        if (draft.warehouse != null && countWarehouses.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              '${l10n.assistantWarehouseLabel}: ${draft.warehouse}',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 12),
        AssistantDateField(
          label: l10n.assistantDateLabel,
          value: draft.postingDate,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(postingDate: v)),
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
            key: ValueKey('cnt-${line.id}'),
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
                  value: line.isMatched
                      ? (line.itemName ?? line.itemCode)
                      : null,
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
                      child: AssistantNumberField.optional(
                        key: ValueKey('cnt-qty-${line.id}'),
                        label: l10n.assistantCountedQty,
                        value: line.countedQty,
                        highlight: line.countedQty == null,
                        enabled: enabled,
                        onChangedOptional: (v) {
                          final current = draft.lines.firstWhere(
                            (l) => l.id == line.id,
                            orElse: () => line,
                          );
                          _replaceLine(
                            v == null
                                ? current.copyWith(clearCountedQty: true)
                                : current.copyWith(countedQty: v),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        line.units.stockUom != null
                            ? '${l10n.assistantInStockUom(line.units.stockUom!)}: '
                                  '${line.currentQty == null ? '—' : assistantFormatQty(line.currentQty!)}'
                            : [
                                l10n.assistantCurrentQty(
                                  line.currentQty == null
                                      ? '—'
                                      : assistantFormatQty(line.currentQty!),
                                ),
                                if (line.uom != null) line.uom!,
                              ].join(' '),
                        key: ValueKey('cnt-current-${line.id}'),
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                if (line.enteredQty != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      l10n.assistantHeard(
                        '${assistantFormatQty(line.enteredQty!)}'
                        '${line.enteredUom == null ? '' : ' ${line.enteredUom}'}',
                      ),
                      key: ValueKey('cnt-heard-${line.id}'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                if (line.askUnit != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      line.askUnit!,
                      key: ValueKey('cnt-ask-${line.id}'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: kAssistantWarnColor,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: enabled ? () => _addLine(context) : null,
            icon: const Icon(Icons.add),
            label: Text(l10n.assistantAddLine),
          ),
        ),
      ],
    );
  }
}
