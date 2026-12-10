import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:jarz_pos/l10n/app_localizations.dart';
import '../../../../core/localization/localization_extensions.dart';
import '../../../../core/localization/user_error_message.dart';
import '../../../../core/widgets/app_drawer.dart';
import '../../data/labels_repository.dart';
import '../../models/label_models.dart';
import '../widgets/label_sheets.dart';

/// "Label swaps" for branch staff: the customer labels kept at their branch,
/// one block per customer, each flavour with the "Label swapped" button.
class BranchLabelSwapsScreen extends ConsumerStatefulWidget {
  const BranchLabelSwapsScreen({super.key});

  @override
  ConsumerState<BranchLabelSwapsScreen> createState() =>
      _BranchLabelSwapsScreenState();
}

class _BranchLabelSwapsScreenState
    extends ConsumerState<BranchLabelSwapsScreen> {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  /// Reused on a retry of the same swap, fresh for every new one.
  final _swapIds = LabelSwapRequestIds();
  bool _saving = false;

  Future<void> _refresh() => ref.refresh(branchSwapLabelsProvider.future);

  Future<void> _swap(BranchSwapLabel label) async {
    final l10n = context.l10n;
    final qty = await showLabelSwapSheet(context, label.itemName);
    if (qty == null || qty <= 0 || !mounted) return;

    setState(() => _saving = true);
    try {
      final result = await ref.read(labelsRepositoryProvider).recordLabelSwap(
            label: label.name,
            qty: qty,
            clientRequestId: _swapIds.idFor(label.name, qty),
          );
      _swapIds.clear();
      _messengerKey.currentState?.showSnackBar(SnackBar(
        content: Text(l10n.labelSwapRecorded(result.qty > 0 ? result.qty : qty)),
      ));
      ref.invalidate(branchSwapLabelsProvider);
    } catch (e) {
      if (!mounted) return;
      _messengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(context.userErrorMessage(e))),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final async = ref.watch(branchSwapLabelsProvider);

    return ScaffoldMessenger(
      key: _messengerKey,
      child: Scaffold(
        drawer: const AppDrawer(),
        appBar: AppBar(title: Text(l10n.labelSwapsTitle)),
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: async.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            // A user with no branch gets "Not permitted": a plain message.
            error: (e, _) => _Message(text: context.userErrorMessage(e)),
            data: (data) => data.customers.isEmpty
                ? _Message(text: l10n.labelSwapsEmpty)
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    children: [
                      for (final customer in data.customers)
                        _CustomerBlock(
                          customer: customer,
                          showLocation: data.branches.length > 1,
                          onSwap: data.canRecord && !_saving ? _swap : null,
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// A scrollable message, so pull-to-refresh still works on it.
class _Message extends StatelessWidget {
  final String text;

  const _Message({required this.text});

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 48),
        Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
      ],
    );
  }
}

class _CustomerBlock extends StatelessWidget {
  final BranchSwapCustomer customer;
  final bool showLocation;
  final void Function(BranchSwapLabel label)? onSwap;

  const _CustomerBlock({
    required this.customer,
    required this.showLocation,
    required this.onSwap,
  });

  Widget? _subtitle(AppLocalizations l10n, BranchSwapLabel label) {
    final parts = [
      if (label.size != null) label.size!,
      if (showLocation && label.storageLocation != null)
        labelLocationName(label.storageLocation!),
      if (label.swappedQtyMonth > 0)
        l10n.labelCardSwappedThisMonth(label.swappedQtyMonth),
    ];
    return parts.isEmpty ? null : Text(parts.join(' · '));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
              child: Text(
                customer.customerName,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            for (final label in customer.labels)
              ListTile(
                key: ValueKey('branch-swap-row-${label.name}'),
                dense: true,
                title: Text(label.itemName),
                subtitle: _subtitle(l10n, label),
                trailing: TextButton.icon(
                  key: ValueKey('label-swap-${label.name}'),
                  onPressed: onSwap == null ? null : () => onSwap!(label),
                  icon: const Icon(Icons.swap_horiz, size: 16),
                  label: Text(l10n.labelSwapAction),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
