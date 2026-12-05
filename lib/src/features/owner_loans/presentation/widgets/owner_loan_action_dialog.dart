import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/localized_formatters.dart';
import '../../../../core/localization/user_error_message.dart';
import '../../models/owner_loan_models.dart';
import '../../state/owner_loans_notifier.dart';
import '../owner_loan_labels.dart';

enum OwnerLoanAction { repay, deposit, move }

/// Pay back / Add money / Move between terms, in one dialog.
///
/// The three differ only in which fields they show: repay and deposit pick a
/// term and a company account (from `cash_sources`); move picks the term to
/// move out of. Repay and move are checked against that term's balance here to
/// save the round trip; the server enforces it regardless.
class OwnerLoanActionDialog extends ConsumerStatefulWidget {
  final OwnerLoanAction action;
  final OwnerLoanOverview overview;

  const OwnerLoanActionDialog({
    super.key,
    required this.action,
    required this.overview,
  });

  /// Returns true when the movement was saved.
  static Future<bool?> show(
    BuildContext context, {
    required OwnerLoanAction action,
    required OwnerLoanOverview overview,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (_) => OwnerLoanActionDialog(action: action, overview: overview),
    );
  }

  @override
  ConsumerState<OwnerLoanActionDialog> createState() =>
      _OwnerLoanActionDialogState();
}

class _OwnerLoanActionDialogState extends ConsumerState<OwnerLoanActionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _remarksController = TextEditingController();
  OwnerLoanTerm _term = OwnerLoanTerm.short;
  String? _account;
  bool _submitting = false;
  String? _error;

  // One key per opened dialog: a retry after a dropped reply is the same
  // request, not a second movement.
  late final String _idempotencyKey =
      'owner-loan-${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}';

  bool get _needsAccount => widget.action != OwnerLoanAction.move;
  bool get _checksBalance => widget.action != OwnerLoanAction.deposit;

  @override
  void initState() {
    super.initState();
    // Start on the term that is actually owed something.
    final overview = widget.overview;
    if (_checksBalance &&
        overview.shortTerm.balance <= 0 &&
        overview.longTerm.balance > 0) {
      _term = OwnerLoanTerm.long;
    }
    final sources = overview.cashSources;
    if (_needsAccount && sources.isNotEmpty) _account = sources.first.account;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _remarksController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final amount = double.parse(_amountController.text.trim());
    final actions = ref.read(ownerLoanActionsProvider.notifier);
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      switch (widget.action) {
        case OwnerLoanAction.repay:
          await actions.repay(
            amount: amount,
            term: _term,
            payingAccount: _account!,
            remarks: _remarksController.text,
            idempotencyKey: _idempotencyKey,
          );
        case OwnerLoanAction.deposit:
          await actions.deposit(
            amount: amount,
            term: _term,
            receivingAccount: _account!,
            remarks: _remarksController.text,
            idempotencyKey: _idempotencyKey,
          );
        case OwnerLoanAction.move:
          await actions.move(
            amount: amount,
            fromTerm: _term,
            remarks: _remarksController.text,
            idempotencyKey: _idempotencyKey,
          );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = context.userErrorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final languageCode = Localizations.localeOf(context).languageCode;
    final lender = widget.overview.lenderName(languageCode);
    final balance = widget.overview.balanceOf(_term).balance;
    final title = switch (widget.action) {
      OwnerLoanAction.repay => l10n.ownerLoanPayBackTitle(lender),
      OwnerLoanAction.deposit => l10n.ownerLoanAddMoneyTitle(lender),
      OwnerLoanAction.move => l10n.ownerLoanMoveTitle,
    };
    final submitLabel = switch (widget.action) {
      OwnerLoanAction.repay => l10n.ownerLoanPayBack,
      OwnerLoanAction.deposit => l10n.ownerLoanAddMoney,
      OwnerLoanAction.move => l10n.ownerLoanMove,
    };
    final sources = widget.overview.cashSources;
    final theme = Theme.of(context);

    return AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<OwnerLoanTerm>(
                key: const ValueKey('owner-loan-term'),
                initialValue: _term,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: widget.action == OwnerLoanAction.move
                      ? l10n.ownerLoanFromTermLabel
                      : l10n.ownerLoanTermLabel,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final term in OwnerLoanTerm.values)
                    DropdownMenuItem(
                      value: term,
                      child: Text(
                        '${ownerLoanTermLabel(l10n, term)} • '
                        '${formatCurrency(context, widget.overview.balanceOf(term).balance)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _submitting
                    ? null
                    : (value) {
                        if (value == null) return;
                        setState(() => _term = value);
                        _formKey.currentState?.validate();
                      },
              ),
              if (widget.action == OwnerLoanAction.move)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    l10n.ownerLoanMoveHint(
                      ownerLoanTermLabel(l10n, _term.other),
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 12),
              TextFormField(
                key: const ValueKey('owner-loan-amount'),
                controller: _amountController,
                enabled: !_submitting,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: l10n.ownerLoanAmountLabel,
                  border: const OutlineInputBorder(),
                ),
                validator: (value) {
                  final amount = double.tryParse((value ?? '').trim());
                  if (amount == null || amount <= 0) {
                    return l10n.ownerLoanAmountInvalid;
                  }
                  if (_checksBalance && amount > balance + 0.005) {
                    return l10n.ownerLoanAmountExceeds(
                      formatCurrency(context, balance),
                    );
                  }
                  return null;
                },
              ),
              if (_needsAccount) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const ValueKey('owner-loan-account'),
                  initialValue: _account,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: widget.action == OwnerLoanAction.repay
                        ? l10n.ownerLoanPayFromLabel
                        : l10n.ownerLoanReceiveInLabel,
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final source in sources)
                      DropdownMenuItem(
                        value: source.account,
                        child: Text(
                          source.localizedLabel(languageCode),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _submitting
                      ? null
                      : (value) => setState(() => _account = value),
                  validator: (value) =>
                      value == null ? l10n.ownerLoanAccountRequired : null,
                ),
                if (sources.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      l10n.ownerLoanNoAccounts,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: theme.colorScheme.error),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _remarksController,
                enabled: !_submitting,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: l10n.ownerLoanRemarkLabel,
                  border: const OutlineInputBorder(),
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _submitting || (_needsAccount && sources.isEmpty)
              ? null
              : _submit,
          child: _submitting
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(submitLabel),
        ),
      ],
    );
  }
}
