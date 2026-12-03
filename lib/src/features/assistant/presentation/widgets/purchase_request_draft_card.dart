import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../purchase/data/purchase_service.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_pickers.dart';
import 'assistant_uom_field.dart';

/// Editable purchase request ("we need 10 kg oil"): items with a quantity and
/// unit, the date they are needed by, and a note.
class PurchaseRequestDraftCard extends ConsumerStatefulWidget {
  const PurchaseRequestDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
    this.posProfiles = const [],
  });

  /// `bootstrap.pos_profiles`: the branches the request may be raised for.
  final List<AssistantPosProfile> posProfiles;

  final PurchaseRequestDraft draft;
  final ValueChanged<PurchaseRequestDraft> onChanged;
  final bool enabled;

  @override
  ConsumerState<PurchaseRequestDraftCard> createState() =>
      _PurchaseRequestDraftCardState();
}

class _PurchaseRequestDraftCardState
    extends ConsumerState<PurchaseRequestDraftCard> {
  /// item_code -> units it can be requested in.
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

  PurchaseRequestDraft get _draft => widget.draft;

  PurchaseRequestLine _current(PurchaseRequestLine line) =>
      _draft.lines.firstWhere((l) => l.id == line.id, orElse: () => line);

  void _replaceLine(PurchaseRequestLine line) {
    widget.onChanged(
      _draft.copyWith(
        lines: [for (final l in _draft.lines) l.id == line.id ? line : l],
      ),
    );
  }

  Future<void> _pickItem(PurchaseRequestLine line) async {
    final pick = await showAssistantItemPicker(
      context,
      kind: AssistantKind.purchaseRequest,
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
      kind: AssistantKind.purchaseRequest,
    );
    if (pick == null || !mounted) return;
    if (pick.uoms.isNotEmpty) _uoms[pick.code] = pick.uoms;
    widget.onChanged(
      _draft.copyWith(
        lines: [
          ..._draft.lines,
          PurchaseRequestLine(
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
    final past = draft.isDateInPast();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.shopping_cart_outlined,
          title: l10n.assistantRequestTitle,
        ),
        if (widget.posProfiles.isNotEmpty) ...[
          AssistantDropdownField(
            key: const ValueKey('pr-branch'),
            label: l10n.assistantBranchLabel,
            value: draft.posProfile,
            options: [
              for (final p in widget.posProfiles)
                AssistantOption(value: p.name, label: p.name),
            ],
            enabled: enabled,
            onChanged: (v) {
              if (v != null && v != draft.posProfile) {
                widget.onChanged(draft.copyWith(posProfile: v));
              }
            },
          ),
          const SizedBox(height: 12),
        ],
        AssistantDateField(
          label: l10n.assistantNeededBy,
          value: draft.scheduleDate,
          enabled: enabled,
          onChanged: (v) => widget.onChanged(draft.copyWith(scheduleDate: v)),
        ),
        if (past)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.assistantDateInPast,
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
            key: ValueKey('pr-${line.id}'),
            warn: !line.isMatched || line.isLowConfidence,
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
                  subtitle: line.currentQty == null
                      ? null
                      : l10n.assistantCurrentStock(
                          assistantFormatQty(line.currentQty!),
                        ),
                  warn: line.isLowConfidence,
                  enabled: enabled,
                  onTap: () => _pickItem(line),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: AssistantNumberField(
                        key: ValueKey('pr-qty-${line.id}'),
                        label: l10n.assistantQtyLabel,
                        value: line.qty,
                        highlight: line.qty <= 0,
                        enabled: enabled,
                        onChanged: (v) =>
                            _replaceLine(_current(line).copyWith(qty: v)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AssistantUomField(
                        value: line.uom,
                        units: _uoms[line.itemCode] ?? line.units.optionNames,
                        enabled: enabled,
                        onChanged: (v) =>
                            _replaceLine(_current(line).copyWith(uom: v)),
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
            onPressed: enabled ? _addLine : null,
            icon: const Icon(Icons.add),
            label: Text(l10n.assistantAddLine),
          ),
        ),
        const SizedBox(height: 4),
        AssistantTextField(
          key: const ValueKey('pr-note'),
          label: l10n.assistantNoteLabel,
          value: draft.note,
          maxLines: 3,
          enabled: enabled,
          onChanged: (v) => widget.onChanged(draft.copyWith(note: v)),
        ),
      ],
    );
  }
}
