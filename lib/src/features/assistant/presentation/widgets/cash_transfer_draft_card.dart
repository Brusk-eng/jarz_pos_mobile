import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';

/// Editable cash move ("move 5000 from the Nasr City drawer to the bank"):
/// the account it leaves, the account it lands in, the amount, the date and a
/// remark. The accounts come from `bootstrap.cash_accounts`.
class CashTransferDraftCard extends StatelessWidget {
  const CashTransferDraftCard({
    super.key,
    required this.draft,
    required this.accounts,
    required this.onChanged,
    this.enabled = true,
  });

  final CashTransferDraft draft;

  /// `bootstrap.cash_accounts`.
  final List<AssistantCashAccount> accounts;
  final ValueChanged<CashTransferDraft> onChanged;
  final bool enabled;

  AssistantCashAccount? _find(String? account) {
    for (final a in accounts) {
      if (a.account == account) return a;
    }
    return null;
  }

  /// The balance shown under a side: the draft's own (fetched when the note
  /// was read, and replaced by the list's when another account is picked);
  /// the bootstrap list only fills in when the draft carries none.
  double? _balance(String? account, double? fromDraft) =>
      fromDraft ?? _find(account)?.balance;

  Widget _side(
    BuildContext context, {
    required Key key,
    required String label,
    required String placeholder,
    required String? account,
    required String? accountLabel,
    required double? balance,
    required ValueChanged<AssistantCashAccount> onPick,
  }) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantDropdownField(
          key: key,
          label: label,
          value: account,
          required: true,
          enabled: enabled,
          placeholder: placeholder,
          options: [
            for (final a in accounts)
              AssistantOption(value: a.account, label: a.label),
            // A side the server matched that is not in the list still shows.
            if (account != null && _find(account) == null)
              AssistantOption(value: account, label: accountLabel ?? account),
          ],
          onChanged: (v) {
            final picked = _find(v);
            if (picked != null) onPick(picked);
          },
        ),
        if (account != null && balance != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4, right: 4),
            child: Text(
              l10n.assistantAccountBalance(assistantFormatMoney(balance)),
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final warnStyle = theme.textTheme.bodySmall?.copyWith(
      color: kAssistantWarnColor,
    );
    final fromBalance = _balance(draft.fromAccount, draft.fromBalance);
    final exceeds = fromBalance != null && draft.amount > fromBalance + 0.005;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.swap_horiz,
          title: l10n.assistantCashTransferTitle,
        ),
        _side(
          context,
          key: const ValueKey('ct-from'),
          label: l10n.assistantFromAccountLabel,
          placeholder: l10n.assistantPickAccount,
          account: draft.fromAccount,
          accountLabel: draft.fromLabel,
          balance: fromBalance,
          onPick: (a) => onChanged(draft.withFrom(a)),
        ),
        const SizedBox(height: 12),
        _side(
          context,
          key: const ValueKey('ct-to'),
          label: l10n.assistantToAccountLabel,
          placeholder: l10n.assistantPickAccount,
          account: draft.toAccount,
          accountLabel: draft.toLabel,
          balance: _balance(draft.toAccount, draft.toBalance),
          onPick: (a) => onChanged(draft.withTo(a)),
        ),
        if (draft.sameAccount)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.assistantSameAccountWarning,
              key: const ValueKey('ct-same'),
              style: warnStyle,
            ),
          ),
        const SizedBox(height: 12),
        AssistantNumberField(
          key: const ValueKey('ct-amount'),
          label: l10n.assistantAmountLabel,
          value: draft.amount,
          highlight: draft.amount <= 0 || exceeds,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(amount: v)),
        ),
        if (exceeds)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              l10n.assistantAmountExceedsBalance(
                assistantFormatMoney(fromBalance),
              ),
              key: const ValueKey('ct-exceeds'),
              style: warnStyle,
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
        AssistantTextField(
          key: const ValueKey('ct-remark'),
          label: l10n.assistantRemarksLabel,
          value: draft.remark,
          maxLines: 3,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(remark: v)),
        ),
      ],
    );
  }
}
