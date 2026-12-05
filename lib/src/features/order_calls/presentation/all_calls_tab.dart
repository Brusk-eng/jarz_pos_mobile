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

/// Phones that report call tracking; null on a backend without the endpoint.
final callDevicesProvider = FutureProvider.autoDispose<CallDevices?>((ref) {
  return ref.watch(orderCallRepositoryProvider).getCallDevices();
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
        ref.invalidate(callDevicesProvider);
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
            const PhonesSection(),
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
          : Text(call.invoices.map(call.displayFor).join('\n'), style: const TextStyle(fontSize: 10)),
    );
  }
}

({String en, String ar, Color color}) deviceStatusStyle(String status) =>
    switch (status) {
      'ok' => (en: 'Sending', ar: 'يرسل', color: Colors.green),
      'permission_off' => (en: 'Permission off', ar: 'الإذن متوقف', color: Colors.red),
      'no_calls' => (en: 'No calls on this phone', ar: 'لا مكالمات على هذا الهاتف', color: Colors.amber),
      'not_syncing' => (en: 'Allowed but not sending', ar: 'مسموح لكن لا يرسل', color: Colors.orange),
      'stale' => (en: 'Not seen recently', ar: 'لم يظهر مؤخرا', color: Colors.grey),
      'not_tracked' => (en: 'Manager phone (not tracked)', ar: 'هاتف مدير (غير متتبع)', color: Colors.grey),
      _ => (en: status, ar: status, color: Colors.grey),
    };

/// Which phones are reporting, and which branch logins have never reported.
class PhonesSection extends ConsumerWidget {
  const PhonesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(callDevicesProvider).valueOrNull;
    if (data == null || (data.devices.isEmpty && data.silentLogins.isEmpty)) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
          child: Text(tr(context, 'Phones', 'الهواتف'),
              style: Theme.of(context).textTheme.titleSmall),
        ),
        for (final s in data.silentLogins)
          ListTile(
            dense: true,
            leading: const Icon(Icons.error_outline, color: Colors.red, size: 20),
            title: Text(s.fullName.isEmpty ? s.user : s.fullName),
            subtitle: s.branches.isEmpty ? null : Text(s.branches),
            trailing: _StatusChip(
              label: tr(context, "Hasn't opened the updated app / never reported",
                  'لم يفتح التطبيق المحدث / لم يبلغ أبدا'),
              color: Colors.red,
            ),
          ),
        for (final d in data.devices)
          Builder(builder: (context) {
            final st = deviceStatusStyle(d.status);
            return ListTile(
              dense: true,
              leading: const Icon(Icons.smartphone, size: 20),
              title: Text(d.fullName.isEmpty ? d.user : d.fullName),
              subtitle: Text([
                if ((d.posProfile ?? '').isNotEmpty) d.posProfile!,
                tr(context, '${d.callsSeen48h} seen · ${d.uploads48h} sent (48h)',
                    '${d.callsSeen48h} ظاهرة · ${d.uploads48h} مرسلة (48 ساعة)'),
              ].join('  ·  ')),
              trailing: _StatusChip(label: tr(context, st.en, st.ar), color: st.color),
            );
          }),
        const Divider(),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 140),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color),
          ),
          child: Text(label,
              maxLines: 2,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 10, color: color.withValues(alpha: 1), fontWeight: FontWeight.w600)),
        ),
      );
}
