import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_pickers.dart';
import 'shortage_fix_panel.dart';

/// Editable production draft: what was made, how many, and when (null = now).
class ProductionDraftCard extends StatelessWidget {
  const ProductionDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final ProductionDraft draft;
  final ValueChanged<ProductionDraft> onChanged;
  final bool enabled;

  static final DateFormat _wire = DateFormat('yyyy-MM-dd HH:mm:ss');
  static final DateFormat _shown = DateFormat('yyyy-MM-dd HH:mm');

  void _replaceLine(ProductionDraftLine line) {
    onChanged(
      draft.copyWith(
        lines: [for (final l in draft.lines) l.id == line.id ? line : l],
      ),
    );
  }

  Future<void> _pickWhen(BuildContext context) async {
    final now = DateTime.now();
    final current = draft.postingDatetime == null
        ? now
        : (DateTime.tryParse(draft.postingDatetime!) ?? now);
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(now.year - 1),
      lastDate: now,
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );
    if (time == null) return;
    final picked = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    onChanged(draft.copyWith(postingDatetime: _wire.format(picked)));
  }

  Future<void> _pickItem(BuildContext context, ProductionDraftLine line) async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.production,
      initialQuery: line.isMatched ? null : line.sourceText,
    );
    if (pick == null) return;
    _replaceLine(
      line.withItem(
        pick.code,
        pick.name,
        stockUom: pick.uom,
        bomName: pick.bomName,
      ),
    );
  }

  Future<void> _addLine(BuildContext context) async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.production,
    );
    if (pick == null) return;
    onChanged(
      draft.copyWith(
        lines: [
          ...draft.lines,
          ProductionDraftLine(
            itemCode: pick.code,
            itemName: pick.name,
            qty: 1,
            stockUom: pick.uom,
            bomName: pick.bomName,
            confidence: AssistantConfidence.high,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final when = draft.postingDatetime == null
        ? null
        : DateTime.tryParse(draft.postingDatetime!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.soup_kitchen_outlined,
          title: l10n.assistantProductionTitle,
        ),
        InkWell(
          onTap: enabled ? () => _pickWhen(context) : null,
          child: InputDecorator(
            decoration: InputDecoration(
              isDense: true,
              labelText: l10n.assistantProducedAt,
              border: const OutlineInputBorder(),
              suffixIcon: draft.postingDatetime == null
                  ? const Icon(Icons.schedule, size: 18)
                  : IconButton(
                      tooltip: l10n.assistantNow,
                      icon: const Icon(Icons.restart_alt, size: 18),
                      onPressed: enabled
                          ? () => onChanged(
                              draft.copyWith(clearPostingDatetime: true),
                            )
                          : null,
                    ),
            ),
            child: Text(
              when == null
                  ? (draft.postingDatetime ?? l10n.assistantNow)
                  : _shown.format(when),
              textDirection: when == null ? null : TextDirection.ltr,
              textAlign: TextAlign.start,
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
            key: ValueKey('prod-${line.id}'),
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
                  subtitle: line.isMatched
                      ? (line.bomName == null
                            ? l10n.assistantBomDefault
                            : l10n.assistantBomLabel(line.bomName!))
                      : null,
                  warn: line.isLowConfidence,
                  enabled: enabled,
                  onTap: () => _pickItem(context, line),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (line.hasBatchSize) ...[
                      Expanded(
                        child: AssistantNumberField(
                          key: ValueKey('prod-batches-${line.id}'),
                          label: l10n.assistantBatchesLabel,
                          value: line.batchesShown ?? 0,
                          enabled: enabled,
                          onChanged: (v) {
                            final current = draft.lines.firstWhere(
                              (l) => l.id == line.id,
                              orElse: () => line,
                            );
                            _replaceLine(current.withBatches(v));
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: AssistantNumberField(
                        key: ValueKey('prod-qty-${line.id}'),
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
                    if (line.stockUom != null) ...[
                      const SizedBox(width: 8),
                      Text(line.stockUom!),
                    ],
                  ],
                ),
                if (line.hasBatchSize)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      [
                        l10n.assistantBatchSize(
                          assistantFormatQty(line.batchQty!),
                          line.batchUom ?? line.stockUom ?? '',
                        ),
                        if (line.batchesApprox)
                          l10n.assistantApproxBatches(
                            assistantFormatQty(
                              (line.batchesShown! * 100).round() / 100,
                            ),
                          ),
                      ].join('  ·  '),
                      key: ValueKey('prod-batch-hint-${line.id}'),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        if (draft.shortageFix != null && draft.shortageFix!.hasItems)
          ShortageFixPanel(
            fix: draft.shortageFix!,
            enabled: enabled,
            onChanged: (f) => onChanged(draft.copyWith(shortageFix: f)),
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
