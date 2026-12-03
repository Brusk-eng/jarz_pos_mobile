import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';
import 'assistant_ref_picker.dart';

/// Editable rent / salary payment ("pay Dokki rent for December").
class MonthlyPaymentDraftCard extends StatelessWidget {
  const MonthlyPaymentDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.sources = const [],
    this.enabled = true,
    this.now,
  });

  final MonthlyPaymentDraft draft;
  final ValueChanged<MonthlyPaymentDraft> onChanged;
  final List<AssistantPaymentSource> sources;
  final bool enabled;
  final DateTime? now;

  Future<void> _pickTarget(BuildContext context) async {
    final l10n = context.l10n;
    final salary = draft.isSalary;
    final hit = await showAssistantRefPicker(
      context,
      kind: salary ? AssistantRefKind.employee : AssistantRefKind.recurring,
      title: salary ? l10n.assistantPickEmployee : l10n.assistantPickRecurring,
      initialQuery: draft.targetCode == null ? draft.targetText : null,
    );
    if (hit == null) return;
    onChanged(
      draft.withTarget(
        target: salary
            ? MonthlyPaymentDraft.targetSalary
            : MonthlyPaymentDraft.targetRecurring,
        code: hit.value,
        label: hit.label,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final warnStyle = theme.textTheme.bodySmall?.copyWith(
      color: kAssistantWarnColor,
    );
    final salary = draft.isSalary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.event_repeat_outlined,
          title: l10n.assistantMonthlyPayTitle,
        ),
        SegmentedButton<String>(
          key: const ValueKey('mp-target'),
          emptySelectionAllowed: true,
          segments: [
            ButtonSegment(
              value: MonthlyPaymentDraft.targetRecurring,
              label: Text(l10n.assistantPayTargetRecurring),
              icon: const Icon(Icons.home_work_outlined),
            ),
            ButtonSegment(
              value: MonthlyPaymentDraft.targetSalary,
              label: Text(l10n.assistantPayTargetSalary),
              icon: const Icon(Icons.badge_outlined),
            ),
          ],
          selected: {if (draft.target != null) draft.target!},
          onSelectionChanged: !enabled
              ? null
              : (sel) {
                  if (sel.isNotEmpty && sel.first != draft.target) {
                    onChanged(draft.withTargetKind(sel.first));
                  }
                },
        ),
        const SizedBox(height: 12),
        AssistantPickTile(
          key: const ValueKey('mp-pick'),
          label: salary
              ? l10n.assistantEmployeeLabel
              : l10n.assistantExpenseLabel,
          value: draft.targetCode == null ? null : draft.targetLabel,
          placeholder: salary
              ? l10n.assistantPickEmployee
              : l10n.assistantPickRecurring,
          heard: draft.targetText,
          enabled: enabled && draft.target != null,
          onTap: () => _pickTarget(context),
        ),
        const SizedBox(height: 12),
        AssistantMonthField(
          key: const ValueKey('mp-month'),
          label: l10n.assistantMonthLabel,
          value: draft.month,
          enabled: enabled,
          now: now,
          onChanged: (v) => onChanged(draft.withMonth(v)),
        ),
        if (draft.dueAmount != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.assistantMonthlyDue(
                assistantFormatMoney(draft.dueAmount!),
                assistantFormatMoney(draft.paidAmount ?? 0),
                assistantFormatMoney(draft.remaining ?? draft.dueAmount!),
              ),
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 12),
        AssistantNumberField(
          key: const ValueKey('mp-amount'),
          label: l10n.assistantAmountLabel,
          value: draft.amount,
          highlight: draft.amount <= 0 || draft.exceedsRemaining,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(amount: v)),
        ),
        if (draft.exceedsRemaining)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.assistantAmountExceedsRemaining(
                assistantFormatMoney(draft.remaining!),
              ),
              style: warnStyle,
            ),
          ),
        const SizedBox(height: 12),
        AssistantDropdownField(
          key: const ValueKey('mp-account'),
          label: l10n.assistantPayingAccountLabel,
          value: draft.payingAccount,
          required: true,
          enabled: enabled,
          placeholder: l10n.assistantPickAccount,
          options: [
            for (final s in sources)
              AssistantOption(value: s.account, label: s.label),
          ],
          onChanged: (v) {
            if (v != null) onChanged(draft.copyWith(payingAccount: v));
          },
        ),
        const SizedBox(height: 12),
        AssistantDateField(
          label: l10n.assistantPaymentDateLabel,
          value: draft.paymentDate,
          enabled: enabled,
          highlight: draft.paymentDate == null,
          onChanged: (v) => onChanged(draft.copyWith(paymentDate: v)),
        ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('mp-remarks'),
          label: l10n.assistantRemarksLabel,
          value: draft.remarks,
          maxLines: 3,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(remarks: v)),
        ),
      ],
    );
  }
}
