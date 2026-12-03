import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../expenses/data/expenses_repository.dart';
import '../../../expenses/models/expense_models.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';

/// Reasons and payment sources, from `jarz_pos.api.expenses.get_expense_bootstrap`
/// (the same list the Expenses screen uses, so the gates match).
final assistantExpenseOptionsProvider =
    FutureProvider.autoDispose<ExpenseBootstrap>((ref) {
  return ref.watch(expensesRepositoryProvider).fetchExpenses();
});

/// Editable expense draft.
///
/// Staff pay from one of their branches (`pos_profile`); a manager pays from
/// an account (`paying_account`). Custody sources are left out: the draft has
/// no field to say "custody", so the server could not post them as such.
class ExpenseDraftCard extends ConsumerWidget {
  const ExpenseDraftCard({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
    this.paymentSources = const [],
  });

  final ExpenseDraft draft;
  final ValueChanged<ExpenseDraft> onChanged;
  final bool enabled;

  /// `bootstrap.expense_payment_sources` (G1). When it is not empty the
  /// "paid from" choice is made from this list and written to `paying_account`
  /// (including the user's own custody); otherwise the screen's own list is
  /// used as before.
  final List<AssistantPaymentSource> paymentSources;

  static String? _sourceIdFor(
    ExpenseDraft draft,
    List<ExpensePaymentSource> sources,
    bool isManager,
  ) {
    for (final s in sources) {
      if (isManager) {
        if (draft.payingAccount != null && s.account == draft.payingAccount) {
          return s.id;
        }
      } else {
        final profile = s.posProfile ?? s.label;
        if (draft.posProfile != null && profile == draft.posProfile) {
          return s.id;
        }
      }
    }
    return null;
  }

  Widget _buildPaymentSourceDropdown(
    BuildContext context,
    InputDecoration Function(String label, {bool warn}) deco,
    bool missingSource,
  ) {
    final known = paymentSources.any((s) => s.account == draft.payingAccount);
    return DropdownButtonFormField<String>(
      key: ValueKey('exp-paysrc-${paymentSources.length}-${draft.payingAccount}'),
      initialValue: draft.payingAccount,
      isExpanded: true,
      decoration: deco(
        context.l10n.assistantExpensePaidFrom,
        warn: missingSource,
      ),
      hint: !missingSource && !known
          ? Text(draft.posProfile ?? draft.payingAccount ?? '')
          : null,
      items: [
        for (final s in paymentSources)
          DropdownMenuItem(
            value: s.account,
            child: Text(s.label, overflow: TextOverflow.ellipsis),
          ),
        if (!known && draft.payingAccount != null)
          DropdownMenuItem(
            value: draft.payingAccount,
            child: Text(draft.payingAccount!, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: !enabled
          ? null
          : (v) {
              if (v != null) onChanged(draft.copyWith(payingAccount: v));
            },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final options = ref.watch(assistantExpenseOptionsProvider);
    final boot = options.valueOrNull;
    final isManager = boot?.isManager ?? (draft.payingAccount != null);
    final sources = (boot?.paymentSources ?? const <ExpensePaymentSource>[])
        .where((s) => !s.isCustody)
        .toList();
    final reasons = boot?.reasons ?? const <ExpenseReason>[];
    final sourceId = _sourceIdFor(draft, sources, isManager);
    final reasonKnown = reasons.any((r) => r.account == draft.reasonAccount);
    final missingReason = draft.reasonAccount == null;
    final missingSource =
        (draft.posProfile == null || draft.posProfile!.isEmpty) &&
            (draft.payingAccount == null || draft.payingAccount!.isEmpty);

    InputDecoration deco(String label, {bool warn = false}) => InputDecoration(
          isDense: true,
          labelText: label,
          border: const OutlineInputBorder(),
          filled: warn,
          fillColor: warn ? kAssistantWarnFill : null,
          enabledBorder: warn
              ? const OutlineInputBorder(
                  borderSide:
                      BorderSide(color: kAssistantWarnColor, width: 1.5),
                )
              : null,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AssistantCardTitle(
          icon: Icons.request_quote_outlined,
          title: l10n.assistantExpenseTitle,
        ),
        if (options.isLoading) const LinearProgressIndicator(minHeight: 2),
        if (options.hasError)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.l10n.assistantLoadFailed,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
                ),
                TextButton(
                  onPressed: () =>
                      ref.invalidate(assistantExpenseOptionsProvider),
                  child: Text(l10n.commonRetry),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        AssistantNumberField(
          key: const ValueKey('exp-amount'),
          label: l10n.assistantAmountLabel,
          value: draft.amount,
          highlight: draft.amount <= 0,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(amount: v)),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: ValueKey('exp-reason-${reasons.length}-${draft.reasonAccount}'),
          initialValue: draft.reasonAccount,
          isExpanded: true,
          decoration: deco(l10n.assistantExpenseReason, warn: missingReason),
          items: [
            for (final r in reasons)
              DropdownMenuItem(
                value: r.account,
                child: Text(
                  r.localizedLabel(lang),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            if (!reasonKnown && draft.reasonAccount != null)
              DropdownMenuItem(
                value: draft.reasonAccount,
                child: Text(
                  draft.reasonLabel ?? draft.reasonAccount!,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: !enabled
              ? null
              : (v) {
                  if (v == null) return;
                  final reason =
                      reasons.where((r) => r.account == v).firstOrNull;
                  onChanged(draft.copyWith(
                    reasonAccount: v,
                    reasonLabel: reason?.localizedLabel(lang),
                  ));
                },
        ),
        const SizedBox(height: 12),
        if (paymentSources.isNotEmpty)
          _buildPaymentSourceDropdown(context, deco, missingSource)
        else
        DropdownButtonFormField<String>(
          key: ValueKey('exp-src-${sources.length}-$sourceId'),
          initialValue: sourceId,
          isExpanded: true,
          decoration: deco(
            isManager ? l10n.assistantExpensePaidFrom : l10n.assistantBranchLabel,
            warn: missingSource,
          ),
          hint: !missingSource && sourceId == null
              ? Text(draft.payingAccount ?? draft.posProfile ?? '')
              : null,
          items: [
            for (final s in sources)
              DropdownMenuItem(
                value: s.id,
                child: Text(
                  s.localizedLabel(lang),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: !enabled
              ? null
              : (v) {
                  final source = sources.where((s) => s.id == v).firstOrNull;
                  if (source == null) return;
                  if (isManager) {
                    final profile = source.posProfile;
                    onChanged(draft.copyWith(
                      payingAccount: source.account,
                      posProfile: profile,
                      clearPosProfile: profile == null,
                    ));
                  } else {
                    onChanged(draft.copyWith(
                      posProfile: source.posProfile ?? source.label,
                      clearPayingAccount: true,
                    ));
                  }
                },
        ),
        const SizedBox(height: 12),
        AssistantDateField(
          label: l10n.assistantDateLabel,
          value: draft.expenseDate,
          enabled: enabled,
          onChanged: (v) => onChanged(draft.copyWith(expenseDate: v)),
        ),
        if (draft.periodFrom != null && draft.periodTo != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l10n.assistantExpensePeriod(draft.periodFrom!, draft.periodTo!),
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 12),
        AssistantTextField(
          key: const ValueKey('exp-remarks'),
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
