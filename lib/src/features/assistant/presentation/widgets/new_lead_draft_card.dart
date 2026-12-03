import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';

/// Editable new B2B lead. Possible duplicates the server found are listed in
/// amber; they never block (the user decides).
class NewLeadDraftCard extends StatelessWidget {
  const NewLeadDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final NewLeadDraft draft;
  final ValueChanged<NewLeadDraft> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.person_add_alt_1_outlined,
          title: l10n.assistantNewLeadTitle,
        ),
        if (draft.possibleDuplicates.isNotEmpty) ...[
          AssistantNoticeBox(
            key: const ValueKey('lead-dups'),
            text: l10n.assistantLeadDuplicates,
            children: [
              for (final d in draft.possibleDuplicates)
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 28, top: 4),
                  child: Text(
                    [if (d.leadName != null) d.leadName!, d.name].join(' · '),
                    textDirection: TextDirection.ltr,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        AssistantTextField(
          key: const ValueKey('lead-name'),
          label: l10n.assistantLeadNameLabel,
          value: draft.leadName,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(leadName: v)),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('lead-company'),
          label: l10n.assistantCompanyLabel,
          value: draft.companyName,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(companyName: v)),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('lead-mobile'),
          label: l10n.assistantMobileLabel,
          value: draft.mobileNo,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(mobileNo: v)),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('lead-area'),
          label: l10n.assistantAreaLabel,
          value: draft.primaryArea,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(primaryArea: v)),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('lead-notes'),
          label: l10n.assistantNoteLabel,
          value: draft.notes,
          maxLines: 4,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(notes: v)),
        ),
      ],
    );
  }
}
