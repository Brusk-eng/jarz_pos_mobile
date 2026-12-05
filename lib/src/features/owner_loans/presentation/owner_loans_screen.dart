import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/localization_extensions.dart';
import '../../../core/localization/localized_formatters.dart';
import '../../../core/localization/user_error_message.dart';
import '../../../core/widgets/app_drawer.dart';
import '../models/owner_loan_models.dart';
import '../state/owner_loans_notifier.dart';
import 'owner_loan_labels.dart';
import 'widgets/owner_loan_action_dialog.dart';

/// Owner loans (قروض المالك): what the company owes the owner, split into a
/// short term (paid back as soon as there is cash) and a long term, with the
/// actions to pay back, add money and move between terms, and the statement.
class OwnerLoansScreen extends ConsumerWidget {
  const OwnerLoansScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final overviewAsync = ref.watch(ownerLoanOverviewProvider);
    final overview = overviewAsync.valueOrNull;

    Widget body;
    if (overview == null) {
      body = overviewAsync.hasError
          ? _ErrorState(
              error: overviewAsync.error,
              onRetry: () => ref.invalidate(ownerLoanOverviewProvider),
            )
          : const Center(child: CircularProgressIndicator());
    } else if (!overview.canRecord) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(ownerLoanIcon, size: 48, color: Colors.grey.shade500),
              const SizedBox(height: 12),
              Text(l10n.ownerLoanNotRecorder, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
    } else {
      body = _OwnerLoansBody(overview: overview);
    }

    return Scaffold(
      appBar: AppBar(title: Text(l10n.ownerLoanTitle)),
      drawer: const AppDrawer(),
      body: body,
    );
  }
}

class _ErrorState extends StatelessWidget {
  final Object? error;
  final VoidCallback onRetry;
  const _ErrorState({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline,
                size: 40, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 12),
            Text(context.userErrorMessage(error), textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(context.l10n.commonRetry),
            ),
          ],
        ),
      ),
    );
  }
}

class _OwnerLoansBody extends ConsumerStatefulWidget {
  final OwnerLoanOverview overview;
  const _OwnerLoansBody({required this.overview});

  @override
  ConsumerState<_OwnerLoansBody> createState() => _OwnerLoansBodyState();
}

class _OwnerLoansBodyState extends ConsumerState<_OwnerLoansBody> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) {
        ref.read(ownerLoanStatementProvider.notifier).loadMore();
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(ownerLoanOverviewProvider);
    await Future.wait([
      ref.read(ownerLoanOverviewProvider.future),
      ref.read(ownerLoanStatementProvider.notifier).load(),
    ]);
  }

  Future<void> _act(OwnerLoanAction action) async {
    final saved = await OwnerLoanActionDialog.show(
      context,
      action: action,
      overview: widget.overview,
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.l10n.ownerLoanSaved)));
    }
  }

  Future<void> _cancel(OwnerLoanEntry entry) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _CancelReasonDialog(),
    );
    if (reason == null || !mounted) return;
    try {
      await ref.read(ownerLoanActionsProvider.notifier).cancelEntry(
            journalEntry: entry.voucherNo ?? '',
            reason: reason,
          );
      messenger.showSnackBar(SnackBar(content: Text(l10n.ownerLoanCancelled)));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(context.userErrorMessage(e))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final overview = widget.overview;
    final statement = ref.watch(ownerLoanStatementProvider);
    final languageCode = Localizations.localeOf(context).languageCode;
    final lender = overview.lenderName(languageCode);

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _TermCard(
            title: l10n.ownerLoanTermShort,
            hint: l10n.ownerLoanShortHint,
            amount: overview.shortTerm.balance,
            icon: Icons.bolt_outlined,
          ),
          const SizedBox(height: 12),
          _TermCard(
            title: l10n.ownerLoanTermLong,
            hint: l10n.ownerLoanLongHint,
            amount: overview.longTerm.balance,
            icon: Icons.hourglass_bottom_outlined,
          ),
          const SizedBox(height: 12),
          _TotalRow(label: l10n.ownerLoanTotal(lender), amount: overview.total),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey('owner-loan-pay-back'),
                onPressed: () => _act(OwnerLoanAction.repay),
                icon: const Icon(Icons.north_east),
                label: Text(l10n.ownerLoanPayBack),
              ),
              OutlinedButton.icon(
                key: const ValueKey('owner-loan-add-money'),
                onPressed: () => _act(OwnerLoanAction.deposit),
                icon: const Icon(Icons.south_west),
                label: Text(l10n.ownerLoanAddMoney),
              ),
              OutlinedButton.icon(
                key: const ValueKey('owner-loan-move'),
                onPressed: () => _act(OwnerLoanAction.move),
                icon: const Icon(Icons.swap_horiz),
                label: Text(l10n.ownerLoanMove),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text(
            l10n.ownerLoanStatementTitle,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final entry in <(OwnerLoanTerm?, String)>[
                  (null, l10n.ownerLoanFilterAll),
                  (OwnerLoanTerm.short, l10n.ownerLoanTermShort),
                  (OwnerLoanTerm.long, l10n.ownerLoanTermLong),
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      key: ValueKey('owner-loan-filter-${entry.$1?.wire ?? 'all'}'),
                      label: Text(entry.$2),
                      selected: statement.term == entry.$1,
                      onSelected: (_) => ref
                          .read(ownerLoanStatementProvider.notifier)
                          .setTerm(entry.$1),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (statement.isLoading && statement.rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (statement.error != null && statement.rows.isEmpty)
            _ErrorState(
              error: statement.error,
              onRetry: () => ref.read(ownerLoanStatementProvider.notifier).load(),
            )
          else if (statement.rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text(l10n.ownerLoanNoEntries)),
            )
          else ...[
            for (final row in statement.rows)
              _EntryTile(entry: row, onCancel: () => _cancel(row)),
            if (statement.isLoadingMore)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
          ],
        ],
      ),
    );
  }
}

class _TermCard extends StatelessWidget {
  final String title;
  final String hint;
  final double amount;
  final IconData icon;
  const _TermCard({
    required this.title,
    required this.hint,
    required this.amount,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(icon, color: ownerLoanColor(context)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleMedium),
                  const SizedBox(height: 2),
                  Text(hint, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatCurrency(context, amount),
              style: theme.textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  final String label;
  final double amount;
  const _TotalRow({required this.label, required this.amount});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context)
        .textTheme
        .titleMedium
        ?.copyWith(fontWeight: FontWeight.w700);
    return Row(
      children: [
        Expanded(child: Text(label, style: style)),
        Text(formatCurrency(context, amount), style: style),
      ],
    );
  }
}

class _EntryTile extends StatelessWidget {
  final OwnerLoanEntry entry;
  final VoidCallback onCancel;
  const _EntryTile({required this.entry, required this.onCancel});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final net = entry.net;
    final owesMore = net >= 0;
    final amountColor = owesMore ? Colors.red.shade700 : Colors.green.shade700;
    final term = entry.term;
    final subtitleParts = [
      if (term != null) ownerLoanTermLabel(l10n, term),
      if (entry.counterpartLabel != null) entry.counterpartLabel!,
      if (entry.postingDate != null)
        formatDateString(context, entry.postingDate),
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(ownerLoanKindIcon(entry.kind)),
      title: Text(ownerLoanKindLabel(l10n, entry.kind)),
      subtitle: Text(
        [
          subtitleParts.join(' • '),
          if (entry.remarks != null) entry.remarks!,
        ].where((s) => s.isNotEmpty).join('\n'),
      ),
      isThreeLine: entry.remarks != null,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${owesMore ? '+' : '-'}${formatCurrency(context, net.abs())}',
            style: theme.textTheme.titleSmall?.copyWith(color: amountColor),
          ),
          if (entry.canCancel)
            IconButton(
              tooltip: l10n.ownerLoanCancelEntry,
              icon: const Icon(Icons.cancel_outlined),
              onPressed: onCancel,
            ),
        ],
      ),
    );
  }
}

class _CancelReasonDialog extends StatefulWidget {
  const _CancelReasonDialog();

  @override
  State<_CancelReasonDialog> createState() => _CancelReasonDialogState();
}

class _CancelReasonDialogState extends State<_CancelReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.ownerLoanCancelEntry),
      content: TextField(
        key: const ValueKey('owner-loan-cancel-reason'),
        controller: _controller,
        autofocus: true,
        maxLines: 2,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: l10n.ownerLoanCancelReasonLabel,
          border: const OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: _controller.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(l10n.ownerLoanCancelConfirm),
        ),
      ],
    );
  }
}
