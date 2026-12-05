import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/localized_formatters.dart';
import '../../models/owner_loan_models.dart';
import '../../state/owner_loans_notifier.dart';
import '../owner_loan_labels.dart';

/// The owner-loan options a purchase may be paid with, as payment-dialog
/// radio tiles (`owner_loan:short` / `owner_loan:long`).
///
/// Offered only when `get_owner_loan_overview` says `can_record`. The balance
/// is a debt, not money on hand, so these tiles never warn about an
/// insufficient balance.
class OwnerLoanPaymentChoices {
  final List<OwnerLoanOption> options;
  final String lenderNameEn;
  final String lenderNameAr;

  const OwnerLoanPaymentChoices({
    required this.options,
    this.lenderNameEn = '',
    this.lenderNameAr = '',
  });

  static const none = OwnerLoanPaymentChoices(options: []);

  bool get isEmpty => options.isEmpty;

  factory OwnerLoanPaymentChoices.fromOverview(OwnerLoanOverview? overview) {
    if (overview == null || !overview.canRecord) return none;
    return OwnerLoanPaymentChoices(
      options: overview.paymentOptions,
      lenderNameEn: overview.lenderNameEn,
      lenderNameAr: overview.lenderNameAr,
    );
  }

  /// Loads a fresh overview. A failure only means no owner-loan options are
  /// offered; the other payment modes are unaffected.
  static Future<OwnerLoanPaymentChoices> load(WidgetRef ref) async {
    final overview = await refreshOwnerLoanOverview(ref);
    return OwnerLoanPaymentChoices.fromOverview(overview);
  }

  String _lender(String languageCode) {
    final arabic = languageCode.toLowerCase().startsWith('ar');
    final preferred = arabic ? lenderNameAr : lenderNameEn;
    final other = arabic ? lenderNameEn : lenderNameAr;
    return preferred.trim().isNotEmpty ? preferred.trim() : other.trim();
  }

  /// Radio tiles for a [RadioGroup] of payment options.
  List<Widget> radioTiles(BuildContext context) {
    if (options.isEmpty) return const [];
    final l10n = context.l10n;
    final languageCode = Localizations.localeOf(context).languageCode;
    final lender = _lender(languageCode);
    return [
      for (final option in options)
        RadioListTile<String>(
          value: option.value,
          secondary: Icon(ownerLoanIcon, color: ownerLoanColor(context)),
          title: Text(ownerLoanOptionTitle(
            l10n,
            lenderName: lender,
            term: option.term,
          )),
          subtitle: Text(
            l10n.ownerLoanOwed(formatCurrency(context, option.balance)),
          ),
          dense: true,
        ),
    ];
  }
}
