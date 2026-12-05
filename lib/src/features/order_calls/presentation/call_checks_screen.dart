import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/user_service.dart';
import '../order_call_models.dart';
import '../order_call_tracker.dart';
import 'all_calls_tab.dart';
import 'order_call_l10n.dart';

/// Managers and line managers (JARZ Manager, line manager, POS/System
/// Manager, Administrator) see calls; nobody else does.
final canViewCallChecksProvider = Provider<bool>((ref) {
  return ref.watch(userRolesFutureProvider).maybeWhen(
        data: (r) => r.canActAsLineManager,
        orElse: () => false,
      );
});

typedef CallChecksRange = ({String from, String to});

final callComplianceProvider =
    FutureProvider.autoDispose.family<CallCompliance, CallChecksRange>((ref, r) {
  return ref
      .watch(orderCallRepositoryProvider)
      .getCompliance(fromDate: r.from, toDate: r.to);
});

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class CallChecksScreen extends ConsumerStatefulWidget {
  const CallChecksScreen({super.key});

  @override
  ConsumerState<CallChecksScreen> createState() => _CallChecksScreenState();
}

class _CallChecksScreenState extends ConsumerState<CallChecksScreen> {
  late DateTimeRange _range;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _range = DateTimeRange(start: today, end: today);
  }

  CallChecksRange get _key => (from: _ymd(_range.start), to: _ymd(_range.end));

  Future<void> _pick() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _range,
    );
    if (picked != null) setState(() => _range = picked);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr(context, 'Call checks', 'متابعة المكالمات')),
          actions: [
            IconButton(
              tooltip: tr(context, 'Date range', 'الفترة'),
              icon: const Icon(Icons.date_range),
              onPressed: _pick,
            ),
          ],
          bottom: TabBar(tabs: [
            Tab(text: tr(context, 'Orders', 'الطلبات')),
            Tab(text: tr(context, 'All calls', 'كل المكالمات')),
          ]),
        ),
        body: TabBarView(children: [
          _buildOrdersTab(context),
          AllCallsTab(range: _key),
        ]),
      ),
    );
  }

  Widget _buildOrdersTab(BuildContext context) {
    final report = ref.watch(callComplianceProvider(_key));
    return RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(callComplianceProvider(_key));
          await ref.read(callComplianceProvider(_key).future).catchError(
                (_) => const CallCompliance(fromDate: '', toDate: ''),
              );
        },
        child: report.when(
          loading: () => ListView(children: const [
            SizedBox(height: 200),
            Center(child: CircularProgressIndicator()),
          ]),
          error: (e, _) => ListView(children: [
            const SizedBox(height: 120),
            Center(child: Text(tr(context, 'Could not load the report', 'تعذر تحميل التقرير'))),
          ]),
          data: (d) => _Body(range: _key, data: d),
        ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.range, required this.data});
  final CallChecksRange range;
  final CallCompliance data;

  @override
  Widget build(BuildContext context) {
    final t = data.totals;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(12),
      children: [
        Text('${range.from}  →  ${range.to}', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        Row(children: [
          _Tile(label: tr(context, 'Dispatched', 'تم إرسالها'), value: '${t.dispatched}'),
          _Tile(label: tr(context, 'Called', 'تم الاتصال'), value: '${t.calledPct.toStringAsFixed(0)}%'),
          _Tile(label: tr(context, 'Reached', 'تم الرد'), value: '${t.reachedPct.toStringAsFixed(0)}%'),
        ]),
        _Heading(tr(context, 'By branch', 'حسب الفرع')),
        for (final b in data.branches)
          ListTile(
            dense: true,
            title: Text(b.posProfile),
            subtitle: Text(tr(
              context,
              '${b.totals.dispatched} dispatched · ${b.totals.called} called · ${b.totals.reached} reached',
              '${b.totals.dispatched} مرسل · ${b.totals.called} اتصال · ${b.totals.reached} رد',
            )),
            trailing: Text(
              '${b.totals.calledPct.toStringAsFixed(0)}% / ${b.totals.reachedPct.toStringAsFixed(0)}%',
            ),
          ),
        _Heading(tr(context, 'By user', 'حسب المستخدم')),
        for (final u in data.byUser)
          ListTile(
            dense: true,
            title: Text(u.fullName.isEmpty ? u.user : u.fullName),
            trailing: Text(tr(context, '${u.calls} calls · ${u.answered} answered',
                '${u.calls} مكالمة · ${u.answered} رد')),
          ),
        _Heading(tr(context, 'Dispatched without a call (${data.uncalled.length})',
            'أُرسلت دون اتصال (${data.uncalled.length})')),
        if (data.uncalled.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(tr(context, 'None', 'لا يوجد')),
          ),
        for (final o in data.uncalled)
          ListTile(
            dense: true,
            leading: const Icon(Icons.phone_disabled, color: Colors.red, size: 20),
            title: Text('${o.displayId}  ·  ${o.customerName.isEmpty ? o.customer : o.customerName}'),
            subtitle: Text([
              o.posProfile,
              if (o.dispatchedAt != null)
                '${_ymd(o.dispatchedAt!)} ${o.dispatchedAt!.hour.toString().padLeft(2, '0')}:${o.dispatchedAt!.minute.toString().padLeft(2, '0')}',
              if (o.callsTotal > 0) tr(context, '${o.callsTotal} call(s)', '${o.callsTotal} مكالمة'),
            ].join('  ·  ')),
          ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleSmall),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(children: [
              Text(value, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );
}
