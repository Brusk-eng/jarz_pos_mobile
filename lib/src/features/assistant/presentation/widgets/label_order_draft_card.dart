import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_ref_picker.dart';

/// Editable customer-label print order (sheets of an existing label).
class LabelOrderDraftCard extends StatelessWidget {
  const LabelOrderDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final LabelOrderDraft draft;
  final ValueChanged<LabelOrderDraft> onChanged;
  final bool enabled;

  Future<void> _pickLabel(BuildContext context) async {
    final hit = await showAssistantRefPicker(
      context,
      kind: AssistantRefKind.label,
      title: context.l10n.assistantPickLabel,
      initialQuery: draft.label == null ? draft.labelText : null,
    );
    if (hit == null || hit.value == draft.label) return;
    onChanged(draft.withLabel(hit.value, hit.label));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final hasLabel = draft.label != null && draft.label!.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.label_outline,
          title: l10n.assistantLabelOrderTitle,
        ),
        AssistantPickTile(
          key: const ValueKey('lo-label'),
          label: l10n.assistantLabelLabel,
          value: hasLabel ? (draft.labelDisplay ?? draft.label) : null,
          subtitle: hasLabel && draft.labelDisplay != null ? draft.label : null,
          placeholder: l10n.assistantPickLabel,
          heard: draft.labelText,
          enabled: enabled,
          onTap: () => _pickLabel(context),
        ),
        const SizedBox(height: 12),
        AssistantNumberField(
          key: const ValueKey('lo-sheets'),
          label: l10n.assistantSheetsLabel,
          value: draft.qtySheets,
          highlight: draft.qtySheets <= 0,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(qtySheets: v)),
        ),
        if (draft.onHand != null || draft.perSheet != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.assistantLabelStock(
                assistantFormatQty(draft.onHand ?? 0),
                assistantFormatQty(draft.perSheet ?? 0),
              ),
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('lo-notes'),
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
