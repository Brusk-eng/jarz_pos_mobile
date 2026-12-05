import 'package:flutter/material.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';

import '../models/owner_loan_models.dart';

/// The icon every owner-loan source/option wears (Purchase payment, Expenses
/// pay-from, monthly pay sheet, the Owner loans screen).
const IconData ownerLoanIcon = Icons.volunteer_activism_outlined;
Color ownerLoanColor(BuildContext context) => Colors.teal.shade700;

String ownerLoanTermLabel(AppLocalizations l10n, OwnerLoanTerm term) =>
    term == OwnerLoanTerm.short ? l10n.ownerLoanTermShort : l10n.ownerLoanTermLong;

/// "Paid by Abdelrahman - short term": the option's title everywhere.
String ownerLoanOptionTitle(
  AppLocalizations l10n, {
  required String lenderName,
  required OwnerLoanTerm? term,
}) {
  final base = l10n.ownerLoanPaidBy(lenderName);
  if (term == null) return base;
  return '$base - ${ownerLoanTermLabel(l10n, term)}';
}

String ownerLoanKindLabel(AppLocalizations l10n, OwnerLoanEntryKind kind) {
  switch (kind) {
    case OwnerLoanEntryKind.purchase:
      return l10n.ownerLoanKindPurchase;
    case OwnerLoanEntryKind.supplierPayment:
      return l10n.ownerLoanKindSupplierPayment;
    case OwnerLoanEntryKind.expense:
      return l10n.ownerLoanKindExpense;
    case OwnerLoanEntryKind.repayment:
      return l10n.ownerLoanKindRepayment;
    case OwnerLoanEntryKind.deposit:
      return l10n.ownerLoanKindDeposit;
    case OwnerLoanEntryKind.move:
      return l10n.ownerLoanKindMove;
    case OwnerLoanEntryKind.other:
      return l10n.ownerLoanKindOther;
  }
}

IconData ownerLoanKindIcon(OwnerLoanEntryKind kind) {
  switch (kind) {
    case OwnerLoanEntryKind.purchase:
      return Icons.shopping_cart_outlined;
    case OwnerLoanEntryKind.supplierPayment:
      return Icons.local_shipping_outlined;
    case OwnerLoanEntryKind.expense:
      return Icons.receipt_long;
    case OwnerLoanEntryKind.repayment:
      return Icons.north_east;
    case OwnerLoanEntryKind.deposit:
      return Icons.south_west;
    case OwnerLoanEntryKind.move:
      return Icons.swap_horiz;
    case OwnerLoanEntryKind.other:
      return Icons.more_horiz;
  }
}
