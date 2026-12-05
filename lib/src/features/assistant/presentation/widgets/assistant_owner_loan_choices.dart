import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/localized_formatters.dart';
import '../../../owner_loans/presentation/owner_loan_labels.dart';
import '../../data/assistant_models.dart';

/// The "paid by the owner" choices on a purchase or supplier-payment draft
/// card, shown under the cash / InstaPay buttons. Renders nothing when the
/// server sent no `owner_loan_options` (the user is not a recorder).
///
/// Picking one writes `owner_loan:short` / `owner_loan:long` to the draft's
/// `payment_option`; picking the selected one again clears it. There is no
/// insufficient-balance warning: the balance shown is what is owed to the
/// owner, not money on hand.
class AssistantOwnerLoanChoices extends StatelessWidget {
  const AssistantOwnerLoanChoices({
    super.key,
    required this.options,
    required this.selected,
    required this.enabled,
    required this.onChanged,
  });

  final List<AssistantOwnerLoanOption> options;
  final String? selected;
  final bool enabled;

  /// Called with the chosen option value, or null to clear it.
  final ValueChanged<String?> onChanged;

  static String _label(
    BuildContext context,
    AssistantOwnerLoanOption option,
    String languageCode,
  ) {
    final arabic = languageCode.toLowerCase().startsWith('ar');
    final preferred = arabic ? option.labelAr : option.labelEn;
    final other = arabic ? option.labelEn : option.labelAr;
    if (preferred != null && preferred.trim().isNotEmpty) return preferred.trim();
    if (other != null && other.trim().isNotEmpty) return other.trim();
    final l10n = context.l10n;
    final term = option.value == PurchaseDraft.paymentOwnerLoanLong
        ? l10n.ownerLoanTermLong
        : l10n.ownerLoanTermShort;
    return '${l10n.ownerLoanFallbackTitle} - $term';
  }

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    final languageCode = Localizations.localeOf(context).languageCode;
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final option in options)
            ChoiceChip(
              key: ValueKey('assistant-${option.value}'),
              avatar: Icon(ownerLoanIcon, size: 18, color: ownerLoanColor(context)),
              label: Text(
                option.balance == null
                    ? _label(context, option, languageCode)
                    : '${_label(context, option, languageCode)} • '
                        '${l10n.ownerLoanOwed(formatCurrency(context, option.balance!))}',
              ),
              selected: selected == option.value,
              onSelected: !enabled
                  ? null
                  : (on) => onChanged(on ? option.value : null),
            ),
        ],
      ),
    );
  }
}
