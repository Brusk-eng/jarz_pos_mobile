import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/localization/localization_extensions.dart';
import '../../../core/localization/localized_formatters.dart';
import '../../../core/localization/user_error_message.dart';
import '../data/factory_desk_repository.dart';
import '../models/desk_till_models.dart';
import '../state/desk_till_providers.dart';

/// Parses an amount typed on either keyboard: Arabic-Indic digits, the Arabic
/// decimal separator and thousands commas. Null when it is not a number.
double? parseTillAmount(String text) {
  const arabicDigits = '٠١٢٣٤٥٦٧٨٩';
  final buffer = StringBuffer();
  for (final rune in text.trim().runes) {
    final char = String.fromCharCode(rune);
    final index = arabicDigits.indexOf(char);
    if (index >= 0) {
      buffer.write(index);
    } else if (char == '٫') {
      buffer.write('.');
    } else if (char == ',' || char == '٬' || char == ' ') {
      continue;
    } else {
      buffer.write(char);
    }
  }
  final value = double.tryParse(buffer.toString());
  if (value == null || value.isNaN || value.isInfinite || value < 0) {
    return null;
  }
  return value;
}

/// The Factory Desk till: what the books say it holds, when it was last
/// counted, a count entry (expected vs counted, confirmed before it posts) and
/// the count history. The desk has no shift; this weekly count replaces it.
class DeskTillScreen extends ConsumerStatefulWidget {
  const DeskTillScreen({super.key});

  @override
  ConsumerState<DeskTillScreen> createState() => _DeskTillScreenState();
}

class _DeskTillScreenState extends ConsumerState<DeskTillScreen> {
  final _countedController = TextEditingController();
  final _remarksController = TextEditingController();
  bool _saving = false;
  String? _error;

  /// Kept across retries of one count, so a reply lost on the way back never
  /// books it twice; a new one is minted once a count succeeds.
  String _requestId = const Uuid().v4();

  @override
  void dispose() {
    _countedController.dispose();
    _remarksController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(deskTillStatusProvider);
    ref.invalidate(deskTillCountsProvider);
    try {
      await ref.read(deskTillStatusProvider.future);
    } catch (_) {
      // The error state renders itself.
    }
  }

  Future<void> _record(DeskTillStatus status) async {
    final l10n = context.l10n;
    final counted = parseTillAmount(_countedController.text);
    if (counted == null) {
      setState(() => _error = l10n.deskTillEnterAmount);
      return;
    }
    final expected = status.balance;
    final difference = tillDifference(expected: expected, counted: counted);
    final confirmed =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: Text(l10n.deskTillConfirmTitle),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _FigureRow(
                  label: l10n.deskTillExpected,
                  value: formatCurrency(dialogContext, expected),
                ),
                _FigureRow(
                  label: l10n.deskTillCounted,
                  value: formatCurrency(dialogContext, counted),
                ),
                const Divider(),
                _DifferenceText(
                  key: const ValueKey('desk-till-confirm-difference'),
                  difference: difference,
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: Text(l10n.commonCancel),
              ),
              FilledButton(
                key: const ValueKey('desk-till-confirm'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(l10n.commonConfirm),
              ),
            ],
          ),
        ) ??
        false;
    if (!confirmed || !mounted) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(factoryDeskRepositoryProvider)
          .recordTillCount(
            countedAmount: counted,
            remarks: _remarksController.text,
            clientRequestId: _requestId,
          );
      if (!mounted) return;
      _requestId = const Uuid().v4();
      _countedController.clear();
      _remarksController.clear();
      setState(() => _saving = false);
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(l10n.deskTillCountSaved)));
      await _refresh();
    } catch (e) {
      if (!mounted) return;
      final text = e.toString().replaceFirst(RegExp(r'^Exception:\s*'), '');
      setState(() {
        _saving = false;
        _error = text.isEmpty ? l10n.deskTillCountFailed : text;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final statusAsync = ref.watch(deskTillStatusProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.deskTillTitle),
        actions: [
          IconButton(
            tooltip: l10n.commonRetry,
            onPressed: _saving ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: statusAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.userErrorMessage(error),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _refresh,
                  child: Text(l10n.commonRetry),
                ),
              ],
            ),
          ),
        ),
        data: (status) => RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _StatusCard(status: status),
              const SizedBox(height: 12),
              if (status.canCount)
                _buildCountCard(context, status)
              else
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      l10n.deskTillCannotCount,
                      key: const ValueKey('desk-till-cannot-count'),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                l10n.deskTillHistory,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              const _CountHistory(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCountCard(BuildContext context, DeskTillStatus status) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final counted = parseTillAmount(_countedController.text);
    return Card(
      key: const ValueKey('desk-till-count-card'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.deskTillCountTitle,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            _FigureRow(
              label: l10n.deskTillExpected,
              value: formatCurrency(context, status.balance),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('desk-till-counted-field'),
              controller: _countedController,
              enabled: !_saving,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: l10n.deskTillCounted,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            if (counted != null) ...[
              const SizedBox(height: 8),
              _DifferenceText(
                key: const ValueKey('desk-till-live-difference'),
                difference: tillDifference(
                  expected: status.balance,
                  counted: counted,
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: _remarksController,
              enabled: !_saving,
              decoration: InputDecoration(
                labelText: l10n.deskTillRemarks,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                key: const ValueKey('desk-till-error'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('desk-till-record'),
              onPressed: _saving ? null : () => _record(status),
              child: _saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.deskTillRecord),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.status});

  final DeskTillStatus status;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final last = status.lastCount;
    final days = status.daysSinceCount;
    return Card(
      key: const ValueKey('desk-till-status'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (status.tillAccount != null)
              Text(status.tillAccount!, style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(l10n.deskTillBalance, style: theme.textTheme.labelLarge),
            Text(
              formatCurrency(context, status.balance),
              key: const ValueKey('desk-till-balance'),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            if (last == null)
              Text(
                l10n.deskTillNeverCounted,
                key: const ValueKey('desk-till-never-counted'),
              )
            else ...[
              Text(
                l10n.deskTillLastCount(
                  formatDateString(context, last.date),
                  formatCurrency(context, last.counted),
                  last.by ?? '-',
                ),
                key: const ValueKey('desk-till-last-count'),
              ),
              _DifferenceText(difference: last.difference),
            ],
            if (days != null)
              Text(
                l10n.deskTillDaysSince(days),
                key: const ValueKey('desk-till-days-since'),
                style: theme.textTheme.bodySmall?.copyWith(
                  // A week is the rule: past it, the line says so in colour.
                  color: days > 7 ? theme.colorScheme.error : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CountHistory extends ConsumerWidget {
  const _CountHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final countsAsync = ref.watch(deskTillCountsProvider);
    return countsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => Text(context.userErrorMessage(error)),
      data: (counts) {
        if (counts.isEmpty) {
          return Text(
            l10n.deskTillNoCounts,
            key: const ValueKey('desk-till-no-counts'),
          );
        }
        return Column(
          children: [
            for (final count in counts)
              Card(
                key: ValueKey('desk-till-count-${count.name}'),
                child: ListTile(
                  leading: const Icon(Icons.history),
                  title: Text(
                    '${formatDateString(context, count.postingDate)}'
                    '  ·  ${formatCurrency(context, count.counted)}',
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.deskTillExpectedValue(
                          formatCurrency(context, count.expected),
                        ),
                      ),
                      _DifferenceText(difference: count.difference),
                      if (count.countedBy != null) Text(count.countedBy!),
                      if (count.remarks != null) Text(count.remarks!),
                    ],
                  ),
                  trailing: count.journalEntry == null
                      ? null
                      : Text(
                          count.journalEntry!,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FigureRow extends StatelessWidget {
  const _FigureRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    );
  }
}

/// "Over by EGP 50.00" / "Short by EGP 20.00" / "Matches the books".
class _DifferenceText extends StatelessWidget {
  const _DifferenceText({super.key, required this.difference});

  final double difference;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final amount = formatCurrency(context, difference.abs());
    final (String text, Color? color) = switch (tillDifferenceKind(
      difference,
    )) {
      TillDifferenceKind.over => (l10n.deskTillOver(amount), scheme.tertiary),
      TillDifferenceKind.short => (l10n.deskTillShort(amount), scheme.error),
      TillDifferenceKind.exact => (l10n.deskTillExact, null),
    };
    return Text(
      text,
      style: TextStyle(color: color, fontWeight: FontWeight.w600),
    );
  }
}
