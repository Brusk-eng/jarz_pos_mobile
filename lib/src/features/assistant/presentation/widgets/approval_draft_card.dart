import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';

/// Approve or reject items of an approval queue: tick the ones to act on.
/// Only the ticked items are sent; rejecting needs a reason.
class ApprovalDraftCard extends StatelessWidget {
  const ApprovalDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final ApprovalDraft draft;
  final ValueChanged<ApprovalDraft> onChanged;
  final bool enabled;

  static String queueLabel(BuildContext context, String? queue) {
    final l10n = context.l10n;
    switch (queue) {
      case ApprovalDraft.queueExpense:
        return l10n.assistantApprovalQueueExpense;
      case ApprovalDraft.queueReceipt:
        return l10n.assistantApprovalQueueReceipt;
      case ApprovalDraft.queueHandover:
        return l10n.assistantApprovalQueueHandover;
      case ApprovalDraft.queuePurchaseRequest:
        return l10n.assistantApprovalQueuePurchaseRequest;
      default:
        return queue ?? '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final warn = theme.textTheme.bodySmall?.copyWith(color: kAssistantWarnColor);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.fact_check_outlined,
          title: '${l10n.assistantApprovalTitle} · '
              '${queueLabel(context, draft.queue)}',
        ),
        SegmentedButton<String>(
          key: const ValueKey('ap-action'),
          segments: [
            ButtonSegment(
              value: ApprovalDraft.actionApprove,
              label: Text(l10n.assistantApprovalApprove),
              icon: const Icon(Icons.check_circle_outline),
            ),
            ButtonSegment(
              value: ApprovalDraft.actionReject,
              label: Text(l10n.assistantApprovalReject),
              icon: const Icon(Icons.cancel_outlined),
            ),
          ],
          selected: {draft.action},
          onSelectionChanged: !enabled
              ? null
              : (sel) {
                  if (sel.isNotEmpty) onChanged(draft.copyWith(action: sel.first));
                },
        ),
        const SizedBox(height: 12),
        if (draft.items.isEmpty)
          Text(l10n.assistantApprovalNoItems, style: warn)
        else ...[
          Text(
            l10n.assistantApprovalSelectedCount(
              draft.selectedItems.length,
              draft.items.length,
            ),
            key: const ValueKey('ap-count'),
            style: theme.textTheme.labelMedium,
          ),
          for (final item in draft.items)
            CheckboxListTile(
              key: ValueKey('ap-item-${item.name}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: item.selected,
              onChanged: !enabled
                  ? null
                  : (v) => onChanged(draft.toggle(item.name, v ?? false)),
              title: Text(item.label ?? item.name),
              subtitle: Text(
                [
                  if (item.who != null) item.who!,
                  if (item.date != null) item.date!,
                  if (item.amount != null) assistantFormatMoney(item.amount!),
                ].join(' · '),
              ),
            ),
        ],
        if (draft.isReject) ...[
          const SizedBox(height: 8),
          AssistantTextField(
            key: const ValueKey('ap-reason'),
            label: l10n.assistantApprovalReasonLabel,
            value: draft.reason,
            maxLines: 3,
            enabled: enabled,
            onChanged: (v) => onChanged(draft.copyWith(reason: v)),
          ),
          if ((draft.reason ?? '').trim().isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(l10n.assistantApprovalReasonRequired, style: warn),
            ),
        ],
      ],
    );
  }
}
