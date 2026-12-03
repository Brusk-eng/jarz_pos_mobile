import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_ref_picker.dart';

/// Editable note to write on an existing order.
class OrderNoteDraftCard extends StatelessWidget {
  const OrderNoteDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final OrderNoteDraft draft;
  final ValueChanged<OrderNoteDraft> onChanged;
  final bool enabled;

  Future<void> _pickInvoice(BuildContext context) async {
    final hit = await showAssistantRefPicker(
      context,
      kind: AssistantRefKind.invoice,
      title: context.l10n.assistantPickOrder,
      initialQuery: draft.invoice == null ? draft.invoiceText : null,
    );
    if (hit == null) return;
    onChanged(draft.withInvoice(hit.value, hit.label));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.sticky_note_2_outlined,
          title: l10n.assistantOrderNoteTitle,
        ),
        AssistantPickTile(
          key: const ValueKey('on-invoice'),
          label: l10n.assistantOrderLabel,
          value: draft.invoice == null
              ? null
              : (draft.invoiceLabel ?? draft.invoice),
          placeholder: l10n.assistantPickOrder,
          heard: draft.invoiceText,
          enabled: enabled,
          onTap: () => _pickInvoice(context),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('on-note'),
          label: l10n.assistantNoteLabel,
          value: draft.note,
          maxLines: 5,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(note: v)),
        ),
      ],
    );
  }
}
