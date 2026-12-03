import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_ref_picker.dart';

/// Editable roster change: a day off (with an optional cover) or a shift.
class RosterChangeDraftCard extends StatelessWidget {
  const RosterChangeDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.options = AssistantRosterOptions.empty,
    this.enabled = true,
    this.preview,
  });

  /// What a weekly change will touch, from the server's dry run.
  final String? preview;

  final RosterChangeDraft draft;
  final ValueChanged<RosterChangeDraft> onChanged;
  final AssistantRosterOptions options;
  final bool enabled;

  Future<void> _pickEmployee(
    BuildContext context, {
    required bool cover,
  }) async {
    final l10n = context.l10n;
    final hit = await showAssistantRefPicker(
      context,
      kind: AssistantRefKind.employee,
      title: cover ? l10n.assistantPickCover : l10n.assistantPickEmployee,
      initialQuery: cover
          ? null
          : (draft.employee == null ? draft.employeeText : null),
    );
    if (hit == null) return;
    onChanged(
      cover
          ? draft.withCover(hit.value, hit.label)
          : draft.withEmployee(hit.value, hit.label),
    );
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
          icon: Icons.calendar_month_outlined,
          title: l10n.assistantRosterTitle,
        ),
        SegmentedButton<String>(
          key: const ValueKey('rc-action'),
          emptySelectionAllowed: true,
          segments: [
            ButtonSegment(
              value: RosterChangeDraft.actionDayOff,
              label: Text(l10n.assistantRosterActionDayOff),
              icon: const Icon(Icons.beach_access_outlined),
            ),
            ButtonSegment(
              value: RosterChangeDraft.actionShift,
              label: Text(l10n.assistantRosterActionShift),
              icon: const Icon(Icons.schedule),
            ),
          ],
          selected: {if (draft.action != null) draft.action!},
          onSelectionChanged: !enabled
              ? null
              : (sel) {
                  if (sel.isNotEmpty) {
                    onChanged(draft.copyWith(action: sel.first));
                  }
                },
        ),
        const SizedBox(height: 12),
        AssistantPickTile(
          key: const ValueKey('rc-employee'),
          label: l10n.assistantEmployeeLabel,
          value: draft.employee == null
              ? null
              : (draft.employeeName ?? draft.employee),
          placeholder: l10n.assistantPickEmployee,
          heard: draft.employeeText,
          enabled: enabled,
          onTap: () => _pickEmployee(context, cover: false),
        ),
        const SizedBox(height: 12),
        AssistantDateField(
          label: l10n.assistantRosterDateLabel,
          value: draft.date,
          enabled: enabled,
          highlight: draft.date == null,
          onChanged: (v) => onChanged(draft.copyWith(date: v)),
        ),
        const SizedBox(height: 12),
        if (draft.action == RosterChangeDraft.actionShift)
          AssistantDropdownField(
            key: const ValueKey('rc-shift'),
            label: l10n.assistantShiftTypeLabel,
            value: draft.shiftType,
            options: options.shiftTypes,
            required: true,
            enabled: enabled,
            onChanged: (v) {
              if (v != null) onChanged(draft.copyWith(shiftType: v));
            },
          ),
        if (draft.isDayOff) ...[
          AssistantDropdownField(
            key: const ValueKey('rc-off'),
            label: l10n.assistantOffTypeLabel,
            value: draft.offType,
            options: options.offTypes,
            required: true,
            enabled: enabled,
            onChanged: (v) {
              if (v != null) onChanged(draft.copyWith(offType: v));
            },
          ),
          const SizedBox(height: 12),
          AssistantPickTile(
            key: const ValueKey('rc-cover'),
            label: l10n.assistantCoverLabel,
            value: draft.hasCover
                ? (draft.coveredByName ?? draft.coveredBy)
                : l10n.assistantCoverNone,
            placeholder: l10n.assistantCoverNone,
            enabled: enabled,
            onTap: () => _pickEmployee(context, cover: true),
          ),
          if (draft.hasCover) ...[
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('rc-cover-clear'),
                onPressed:
                    enabled ? () => onChanged(draft.withoutCover()) : null,
                child: Text(l10n.assistantCoverNone),
              ),
            ),
            if (draft.coveredBy == draft.employee)
              Text(l10n.assistantCoverSamePerson, style: warnStyle),
            const SizedBox(height: 4),
            AssistantDropdownField(
              key: const ValueKey('rc-cover-shift'),
              label: l10n.assistantCoverShiftLabel,
              value: draft.coverShiftType,
              options: options.shiftTypes,
              required: true,
              enabled: enabled,
              onChanged: (v) {
                if (v != null) onChanged(draft.copyWith(coverShiftType: v));
              },
            ),
          ],
        ],
        SwitchListTile(
          key: const ValueKey('rc-weekly'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.assistantRosterRepeatWeekly),
          value: draft.repeatWeekly,
          onChanged: enabled
              ? (v) => onChanged(draft.copyWith(repeatWeekly: v))
              : null,
        ),
        if (draft.repeatWeekly && (preview ?? '').isNotEmpty)
          Container(
            key: const ValueKey('rc-preview'),
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.assistantRosterPreviewLabel,
                  style: theme.textTheme.labelMedium,
                ),
                const SizedBox(height: 4),
                Text(preview!),
              ],
            ),
          ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('rc-notes'),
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
