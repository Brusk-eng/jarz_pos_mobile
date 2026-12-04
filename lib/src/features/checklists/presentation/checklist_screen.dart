import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../../core/localization/localization_extensions.dart';
import '../../../core/widgets/app_drawer.dart';
import '../models/checklist_models.dart';
import '../state/checklist_providers.dart';
import 'checklist_labels.dart';
import 'widgets/checklist_item_card.dart';
import 'widgets/checklist_sheets.dart';

/// "Today's checklist" (`/checklist`): what this person must do today, at the
/// place they work. Open to every signed-in user.
///
/// Built for staff on the floor: one big header (where, and how many done),
/// big cards, a tap opens one sheet with one big button. No filters, no menus.
class ChecklistScreen extends ConsumerWidget {
  const ChecklistScreen({super.key});

  Future<void> _open(
    BuildContext context,
    WidgetRef ref,
    ChecklistItem item,
  ) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    if (item.isPending && item.canComplete) {
      final done = await showChecklistCompleteSheet(context, item);
      if (done) {
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: checklistGreen,
            content: Text(
              l10n.checklistSavedToast,
              style: const TextStyle(fontSize: 16),
            ),
          ),
        );
      }
      return;
    }
    if (!context.mounted) return;
    await showChecklistItemDetailSheet(
      context,
      item,
      onUndo: item.isDone && item.canUndo
          ? () => ref.read(myChecklistProvider.notifier).undo(item)
          : null,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final state = ref.watch(myChecklistProvider);
    final notifier = ref.read(myChecklistProvider.notifier);
    final data = state.data;

    Widget body;
    if (data == null && state.isLoading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (data == null) {
      body = _Message(
        icon: Icons.cloud_off,
        text: state.error == null
            ? l10n.checklistEmpty
            : checklistErrorMessage(context, state.error!),
        action: FilledButton.icon(
          onPressed: notifier.refresh,
          icon: const Icon(Icons.refresh),
          label: Text(l10n.commonRetry),
        ),
      );
    } else {
      final now = DateTime.now();
      Widget card(ChecklistItem item) => ChecklistItemCard(
        key: ValueKey('checklist-item-${item.name}'),
        item: item,
        now: now,
        busy: state.busy.contains(item.name),
        onTap: () => _open(context, ref, item),
      );
      body = RefreshIndicator(
        onRefresh: notifier.refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
          children: [
            _Header(
              data: data,
              selected: state.location ?? data.location,
              onSelect: notifier.selectLocation,
            ),
            if (state.isLoading) const LinearProgressIndicator(minHeight: 2),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  checklistErrorMessage(context, state.error!),
                  style: const TextStyle(color: checklistRed),
                ),
              ),
            if (data.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 48),
                child: _Message(
                  icon: Icons.task_alt,
                  text: l10n.checklistEmpty,
                ),
              ),
            if (data.personItems.isNotEmpty) ...[
              _SectionTitle(icon: Icons.person, text: l10n.checklistForYou),
              ...data.personItems.map(card),
            ],
            if (data.items.isNotEmpty) ...[
              if (data.personItems.isNotEmpty)
                _SectionTitle(
                  icon: Icons.store_outlined,
                  text: data.locationLabel ?? l10n.checklistTitle,
                ),
              ...data.items.map(card),
            ],
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.checklistTitle),
        actions: [
          IconButton(
            tooltip: l10n.commonRetry,
            icon: const Icon(Icons.refresh),
            onPressed: state.isLoading ? null : notifier.refresh,
          ),
        ],
      ),
      drawer: const AppDrawer(),
      body: body,
    );
  }
}

class _Header extends StatelessWidget {
  final MyChecklist data;
  final String? selected;
  final ValueChanged<String> onSelect;

  const _Header({
    required this.data,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final counts = data.counts;
    final number = NumberFormat.decimalPattern(l10n.localeName);
    final progress = counts.total == 0 ? 0.0 : counts.done / counts.total;
    final allDone = counts.total > 0 && counts.done >= counts.total;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (data.locationLabel != null)
                      Row(
                        children: [
                          Icon(Icons.store, color: scheme.primary, size: 28),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              data.locationLabel!,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    if (counts.overdue > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        l10n.checklistOverdueCount(
                          number.format(counts.overdue),
                        ),
                        style: const TextStyle(
                          color: checklistRed,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ] else if (allDone) ...[
                      const SizedBox(height: 6),
                      Text(
                        l10n.checklistAllDone,
                        style: const TextStyle(
                          color: checklistGreen,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (counts.total > 0)
                SizedBox(
                  width: 84,
                  height: 84,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: progress,
                        strokeWidth: 8,
                        backgroundColor: scheme.surfaceContainerHighest,
                        color: allDone ? checklistGreen : scheme.primary,
                      ),
                      Center(
                        child: Text(
                          '${number.format(counts.done)} / ${number.format(counts.total)}',
                          key: const ValueKey('checklist-progress'),
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (data.locations.length > 1) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final l in data.locations)
                  ChoiceChip(
                    label: Text(
                      l.display,
                      style: const TextStyle(fontSize: 16),
                    ),
                    selected: l.location == selected,
                    onSelected: (_) => onSelect(l.location),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final IconData icon;
  final String text;
  const _SectionTitle({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
      child: Row(
        children: [
          Icon(icon, size: 22, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            text,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  final IconData icon;
  final String text;
  final Widget? action;
  const _Message({required this.icon, required this.text, this.action});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 72, color: scheme.outline),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}
