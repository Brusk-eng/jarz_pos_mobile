import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/localization/localization_extensions.dart';
import '../../../core/localization/user_error_message.dart';
import '../data/models/send_history.dart';
import '../data/send_history_service.dart';
import '../domain/send_history_days.dart';

// Strings are inline EN/AR (not `.arb`) on purpose: a new `.arb` key forces a
// full APK release instead of a Shorebird patch.
bool _ar(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

String _t(BuildContext context, String en, String ar) => _ar(context) ? ar : en;

/// Opens the "Sent to branches" history for [sourceWarehouse].
Future<void> showSendHistory(BuildContext context, String sourceWarehouse) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => SendHistoryPage(sourceWarehouse: sourceWarehouse),
    ),
  );
}

/// What was sent through the Send to branches screen, grouped by day, one
/// compact card per send.
class SendHistoryPage extends ConsumerStatefulWidget {
  const SendHistoryPage({super.key, required this.sourceWarehouse});

  final String sourceWarehouse;

  @override
  ConsumerState<SendHistoryPage> createState() => _SendHistoryPageState();
}

class _SendHistoryPageState extends ConsumerState<SendHistoryPage> {
  int _days = 14;
  String? _branch;

  @override
  Widget build(BuildContext context) {
    final args = (warehouse: widget.sourceWarehouse, days: _days);
    final async = ref.watch(sendHistoryProvider(args));
    final history = async.valueOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(_t(context, 'Sent to branches', 'المرسل للفروع')),
        actions: [
          IconButton(
            tooltip: _t(context, 'Refresh', 'تحديث'),
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(sendHistoryProvider(args)),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 0),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  for (final d in const [7, 14, 30])
                    ButtonSegment(
                      value: d,
                      label: Text(_t(context, '$d days', '$d يوم')),
                    ),
                ],
                selected: {_days},
                onSelectionChanged: (v) => setState(() {
                  _days = v.first;
                  _branch = null;
                }),
              ),
            ),
          ),
          if (history != null)
            _BranchChips(
              branches: branchesIn(history.sends),
              selected: _branch,
              onSelected: (b) => setState(() => _branch = b),
            ),
          Expanded(child: _body(context, async, args, history)),
        ],
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AsyncValue<SendHistory> async,
    ({String warehouse, int days}) args,
    SendHistory? history,
  ) {
    if (history == null && async.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (history == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _t(context, 'Could not load the history', 'تعذر تحميل السجل'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                context.userErrorMessage(async.error),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => ref.invalidate(sendHistoryProvider(args)),
                child: Text(context.l10n.commonRetry),
              ),
            ],
          ),
        ),
      );
    }
    final sends = [
      for (final s in history.sends)
        if (_branch == null || s.branch == _branch) s,
    ];
    if (sends.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _t(
              context,
              'Nothing was sent in the last $_days days.',
              'لم يتم إرسال شيء خلال آخر $_days يوم.',
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final days = groupSendsByDay(sends);
    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 12, 24),
      children: [
        for (final day in days) ...[
          _DayHeader(day: day),
          for (final send in day.sends)
            _SendCard(key: ValueKey(send.name), send: send),
        ],
      ],
    );
  }
}

class _BranchChips extends StatelessWidget {
  const _BranchChips({
    required this.branches,
    required this.selected,
    required this.onSelected,
  });

  final List<String> branches;
  final String? selected;
  final void Function(String? branch) onSelected;

  @override
  Widget build(BuildContext context) {
    if (branches.length < 2) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 0),
      child: Row(
        children: [
          ChoiceChip(
            label: Text(_t(context, 'All', 'الكل')),
            selected: selected == null,
            onSelected: (_) => onSelected(null),
          ),
          for (final b in branches)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: ChoiceChip(
                label: Text(b),
                selected: selected == b,
                onSelected: (_) => onSelected(b),
              ),
            ),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({required this.day});

  final SendDay day;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final d = day.day;
    String label;
    if (d == null) {
      label = '—';
    } else {
      final ago = daysAgo(d, DateTime.now());
      label = ago == 0
          ? _t(context, 'Today', 'اليوم')
          : ago == 1
          ? _t(context, 'Yesterday', 'أمس')
          : DateFormat(
              'EEE d MMM',
              Localizations.localeOf(context).toLanguageTag(),
            ).format(d);
    }
    final n = day.sends.length;
    final summary = _t(
      context,
      '$n ${n == 1 ? 'send' : 'sends'} · ${formatQty(day.jars)} jars',
      '$n ${n == 1 ? 'إرسال' : 'إرساليات'} · ${formatQty(day.jars)} برطمان',
    );
    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 14, bottom: 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
          Text(summary, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

({String label, Color color}) _statusStyle(BuildContext context, SendRecord s) {
  switch (s.status) {
    case SendStatus.received:
      return s.wasChanged
          ? (
              label: _t(
                context,
                'Received with changes',
                'تم الاستلام مع تعديلات',
              ),
              color: Colors.orange.shade800,
            )
          : (
              label: _t(context, 'Received', 'تم الاستلام'),
              color: Colors.green.shade700,
            );
    case SendStatus.rejected:
      return (
        label: _t(context, 'Rejected', 'مرفوض'),
        color: Colors.red.shade700,
      );
    case SendStatus.cancelled:
      return (
        label: _t(context, 'Cancelled', 'ملغي'),
        color: Colors.grey.shade600,
      );
    case SendStatus.direct:
      return (
        label: _t(context, 'Direct transfer', 'تحويل مباشر'),
        color: Colors.blue.shade700,
      );
    case SendStatus.pending:
      return (
        label: _t(context, 'Waiting for branch', 'في انتظار الفرع'),
        color: Colors.amber.shade800,
      );
  }
}

class _SendCard extends StatefulWidget {
  const _SendCard({super.key, required this.send});

  final SendRecord send;

  @override
  State<_SendCard> createState() => _SendCardState();
}

class _SendCardState extends State<_SendCard> {
  bool _open = false;

  String _time(DateTime? t) => t == null ? '' : DateFormat('HH:mm').format(t);

  String _dateTime(BuildContext context, DateTime? t) => t == null
      ? ''
      : DateFormat(
          'd MMM HH:mm',
          Localizations.localeOf(context).toLanguageTag(),
        ).format(t);

  @override
  Widget build(BuildContext context) {
    final s = widget.send;
    final theme = Theme.of(context);
    final style = _statusStyle(context, s);
    final struck = s.status == SendStatus.cancelled;
    final jars = _t(
      context,
      '${formatQty(s.totalSent)} jars',
      '${formatQty(s.totalSent)} برطمان',
    );
    final cartons = s.cartons > 0
        ? _t(
            context,
            '${s.cartons} ${s.cartons == 1 ? 'carton' : 'cartons'}',
            '${s.cartons} ${s.cartons == 1 ? 'كرتونة' : 'كراتين'}',
          )
        : null;
    final totals = [jars, ?cartons].join(' · ');
    final items = [...s.items]
      ..sort(
        (a, b) => a.itemName.toLowerCase().compareTo(b.itemName.toLowerCase()),
      );
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      s.branch.isEmpty
                          ? _t(context, 'Branch not set', 'فرع غير محدد')
                          : s.branch,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(_time(s.sentAt), style: theme.textTheme.bodySmall),
                  Icon(_open ? Icons.expand_less : Icons.expand_more, size: 20),
                ],
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      totals,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        decoration: struck ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                  _StatusChip(label: style.label, color: style.color),
                ],
              ),
              if (_open) ...[
                const Divider(height: 20),
                for (final i in items) _ItemLine(item: i),
                const SizedBox(height: 8),
                ..._footer(context, s),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _footer(BuildContext context, SendRecord s) {
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final lines = <String>[];
    if (s.sentBy.isNotEmpty || s.sentAt != null) {
      lines.add(
        '${_t(context, 'Sent by', 'أرسله')} ${s.sentBy} · ${_time(s.sentAt)}',
      );
    }
    if (s.closedBy.isNotEmpty || s.closedAt != null) {
      final verb = switch (s.status) {
        SendStatus.rejected => _t(context, 'Rejected by', 'رفضه'),
        SendStatus.cancelled => _t(context, 'Cancelled by', 'ألغاه'),
        _ => _t(context, 'Received by', 'استلمه'),
      };
      lines.add('$verb ${s.closedBy} · ${_dateTime(context, s.closedAt)}');
    }
    if (s.status == SendStatus.rejected && s.rejectReason != null) {
      lines.add('${_t(context, 'Reason', 'السبب')}: ${s.rejectReason}');
    }
    return [for (final l in lines) Text(l.trim(), style: small)];
  }
}

class _ItemLine extends StatelessWidget {
  const _ItemLine({required this.item});

  final SendHistoryItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final differs = item.differs;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(item.itemName)),
          Text(
            differs
                ? '${formatQty(item.sentQty)} → ${formatQty(item.receivedQty!)}'
                : formatQty(item.sentQty),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: differs ? FontWeight.w700 : null,
              color: differs ? Colors.orange.shade800 : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
