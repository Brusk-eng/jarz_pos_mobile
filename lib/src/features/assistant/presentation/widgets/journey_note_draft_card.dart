import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_ref_picker.dart';

/// Editable B2B visit note on a lead / customer, with an optional next step.
class JourneyNoteDraftCard extends StatelessWidget {
  const JourneyNoteDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final JourneyNoteDraft draft;
  final ValueChanged<JourneyNoteDraft> onChanged;
  final bool enabled;

  Future<void> _pickParty(BuildContext context) async {
    final hit = await showAssistantRefPicker(
      context,
      kind: AssistantRefKind.party,
      title: context.l10n.assistantPickParty,
      initialQuery: draft.referenceName == null ? draft.referenceText : null,
    );
    if (hit == null) return;
    // The party search returns `Lead::<name>` / `Customer::<name>`.
    final split = hit.value.indexOf('::');
    if (split <= 0) return;
    onChanged(
      draft.withReference(
        hit.value.substring(0, split),
        hit.value.substring(split + 2),
        hit.label,
      ),
    );
  }

  List<AssistantOption> _types(BuildContext context) {
    final l10n = context.l10n;
    return [
      AssistantOption(value: 'Visit', label: l10n.journeyTypeVisit),
      AssistantOption(value: 'Call', label: l10n.journeyTypeCall),
      AssistantOption(value: 'WhatsApp', label: l10n.journeyTypeWhatsapp),
      AssistantOption(value: 'Sample Drop', label: l10n.journeyTypeSampleDrop),
      AssistantOption(value: 'Meeting', label: l10n.journeyTypeMeeting),
      AssistantOption(value: 'Email', label: l10n.journeyTypeEmail),
      AssistantOption(value: 'Other', label: l10n.journeyTypeOther),
    ];
  }

  List<AssistantOption> _outcomes(BuildContext context) {
    final l10n = context.l10n;
    return [
      AssistantOption(
        value: 'Interested',
        label: l10n.journeyOutcomeInterested,
      ),
      AssistantOption(
        value: 'Needs Follow-up',
        label: l10n.journeyOutcomeNeedsFollowUp,
      ),
      AssistantOption(
        value: 'Sample Requested',
        label: l10n.journeyOutcomeSampleRequested,
      ),
      AssistantOption(
        value: 'Order Placed',
        label: l10n.journeyOutcomeOrderPlaced,
      ),
      AssistantOption(value: 'Not Now', label: l10n.journeyOutcomeNotNow),
      AssistantOption(value: 'Rejected', label: l10n.journeyOutcomeRejected),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.storefront_outlined,
          title: l10n.assistantJourneyTitle,
        ),
        AssistantPickTile(
          key: const ValueKey('jn-party'),
          label: l10n.assistantPartyLabel,
          value: draft.referenceName == null
              ? null
              : (draft.referenceLabel ?? draft.referenceName),
          subtitle: draft.referenceName == null ? null : draft.referenceDoctype,
          placeholder: l10n.assistantPickParty,
          heard: draft.referenceText,
          enabled: enabled,
          onTap: () => _pickParty(context),
        ),
        const SizedBox(height: 12),
        AssistantDateField(
          label: l10n.assistantEntryDateLabel,
          value: draft.entryDate,
          enabled: enabled,
          highlight: draft.entryDate == null,
          onChanged: (v) => onChanged(draft.copyWith(entryDate: v)),
        ),
        const SizedBox(height: 12),
        AssistantDropdownField(
          key: const ValueKey('jn-type'),
          label: l10n.assistantEntryTypeLabel,
          value: draft.entryType,
          options: _types(context),
          enabled: enabled,
          noneLabel: l10n.assistantNoneOption,
          onChanged: (v) => onChanged(
            v == null
                ? draft.copyWith(clearEntryType: true)
                : draft.copyWith(entryType: v),
          ),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('jn-note'),
          label: l10n.assistantNoteLabel,
          value: draft.note,
          maxLines: 5,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(note: v)),
        ),
        const SizedBox(height: 12),
        AssistantDropdownField(
          key: const ValueKey('jn-outcome'),
          label: l10n.assistantOutcomeLabel,
          value: draft.outcome,
          options: _outcomes(context),
          enabled: enabled,
          noneLabel: l10n.assistantNoneOption,
          onChanged: (v) => onChanged(
            v == null
                ? draft.copyWith(clearOutcome: true)
                : draft.copyWith(outcome: v),
          ),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('jn-contact'),
          label: l10n.assistantContactPersonLabel,
          value: draft.contactPerson,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(contactPerson: v)),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('jn-role'),
          label: l10n.assistantContactRoleLabel,
          value: draft.contactRole,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(contactRole: v)),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('jn-phone'),
          label: l10n.assistantContactPhoneLabel,
          value: draft.contactPhone,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(contactPhone: v)),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('jn-next'),
          label: l10n.assistantNextActionLabel,
          value: draft.nextAction,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(nextAction: v)),
        ),
        const SizedBox(height: 12),
        AssistantDateField(
          label: l10n.assistantNextActionDateLabel,
          value: draft.nextActionDate,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(nextActionDate: v)),
          onClear: () => onChanged(draft.copyWith(clearNextActionDate: true)),
        ),
      ],
    );
  }
}
