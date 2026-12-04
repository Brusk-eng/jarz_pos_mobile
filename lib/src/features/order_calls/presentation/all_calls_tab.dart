import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../order_call_models.dart';
import '../order_call_tracker.dart';
import 'order_call_l10n.dart';

typedef AllCallsQuery = ({String from, String to, bool onlyUnmatched});

final deviceCallsProvider =
    FutureProvider.autoDispose.family<DeviceCalls, AllCallsQuery>((ref, q) {
  return ref.watch(orderCallRepositoryProvider).getDeviceCalls(
        fromDate: q.from,
        toDate: q.to,
        onlyUnmatched: q.onlyUnmatched,
      );
});

String formatCallDuration(int seconds) {
  final m = seconds ~/ 60;
  final s = seconds % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

class AllCallsTab extends ConsumerStatefulWidget {
  const AllCallsTab({super.key, required this.range});
  final ({String from, String to}) range;

  @override
  ConsumerState<AllCallsTab> createState() => _AllCallsTabState();
}

class _AllCallsTabState extends ConsumerState<AllCallsTab> {
  bool _onlyUnmatched = false;

  AllCallsQuery get _q =>
      (from: widget.range.from, to: widget.range.to, onlyUnmatched: _onlyUnmatched);

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(deviceCallsProvider(_q));
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(deviceCallsProvider(_q));
        await ref
            .read(deviceCallsProvider(_q).future)
            .catchError((_) => const DeviceCalls());
      },
      child: data.when(
        loading: () => ListView(children: const [
          SizedBox(height: 200),
          Center(child: CircularProgressIndicator()),
        ]),
        error: (e, _) => ListView(children: [
          const SizedBox(height: 120),
          Center(child: Text(tr(context, 'Could not load calls', 'تعذر تحميل المكالمات'))),
        ]),
        data: (d) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          children: [
            Row(children: [
              _t(context, tr(context, 'Calls', 'المكالمات'), '${d.totals.calls}'),
              _t(context, tr(context, 'Out / In', 'صادر / وارد'),
                  '${d.totals.outgoing}/${d.totals.incoming}'),
              _t(context, tr(context, 'Answered', 'تم الرد'), '${d.totals.answered}'),
            ]),
            Row(children: [
              _t(context, tr(context, 'No order', 'بدون طلب'), '${d.totals.unmatched}'),
              _t(context, tr(context, 'Talk time', 'مدة الحديث'),
                  formatCallDuration(d.totals.talkSeconds)),
            ]),
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(tr(context, 'Only calls with no order', 'المكالمات بدون طلب فقط')),
              value: _onlyUnmatched,
              onChanged: (v) => setState(() => _onlyUnmatched = v),
            ),
            for (final u in d.byUser)
              ListTile(
                dense: true,
                title: Text(u.fullName.isEmpty ? u.user : u.fullName),
                subtitle: Text(tr(
                  context,
                  '${u.totals.outgoing} out · ${u.totals.incoming} in · ${u.totals.unmatched} no order',
                  '${u.totals.outgoing} صادر · ${u.totals.incoming} وارد · ${u.totals.unmatched} بدون طلب',
                )),
                trailing: Text(tr(
                  context,
                  '${u.totals.calls} calls · ${formatCallDuration(u.totals.talkSeconds)}',
                  '${u.totals.calls} مكالمة · ${formatCallDuration(u.totals.talkSeconds)}',
                )),
              ),
            const Divider(),
            if (d.calls.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(tr(context, 'No calls', 'لا توجد مكالمات')),
              ),
            for (final c in d.calls) DeviceCallTile(call: c),
          ],
        ),
      ),
    );
  }

  Widget _t(BuildContext context, String label, String value) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(children: [
              Text(value, style: Theme.of(context).textTheme.titleLarge),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );
}

class DeviceCallTile extends StatelessWidget {
  const DeviceCallTile({super.key, required this.call});
  final DeviceCallRow call;

  @override
  Widget build(BuildContext context) {
    final out = call.direction == 'Outgoing';
    final at = call.startedAt;
    final time = at == null
        ? ''
        : '${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')} '
            '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    final who = (call.loggedByName ?? call.loggedBy ?? '');
    return ListTile(
      dense: true,
      leading: Icon(
        out ? Icons.call_made : Icons.call_received,
        color: call.answered ? Colors.green : Colors.amber.shade800,
        size: 20,
      ),
      title: Text(call.customerName.isEmpty ? call.phone : '${call.customerName} · ${call.phone}'),
      subtitle: Text([
        time,
        formatCallDuration(call.durationSeconds),
        if (who.isNotEmpty) who,
      ].join('  ·  ')),
      trailing: call.invoices.isEmpty
          ? Chip(
              label: Text(tr(context, 'No order', 'بدون طلب'),
                  style: const TextStyle(fontSize: 10)),
              visualDensity: VisualDensity.compact,
            )
          : Text(call.invoices.join('\n'), style: const TextStyle(fontSize: 10)),
    );
  }
}
