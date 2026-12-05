import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';
import '../tasks/staff_json.dart';
import 'staff_error_text.dart';
import 'staff_requests_providers.dart';

/// My advances and day-off requests, with a FAB to file a new one.
class StaffRequestsScreen extends ConsumerWidget {
  const StaffRequestsScreen({super.key});

  Future<void> _cancel(
      BuildContext context, WidgetRef ref, StaffRequest r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'Cancel this request?', 'تلغي الطلب ده؟')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr(ctx, 'No', 'لأ'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr(ctx, 'Yes, cancel', 'أيوه، إلغي'))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final api = ref.read(staffApiProvider);
      final res = r.isAdvance
          ? await api.post(
              'jarz_pos.api.staff.cancel_my_advance_request', {'name': r.name})
          : await api.post('jarz_pos.api.staff.cancel_request',
              {'doctype': r.effectiveDoctype, 'name': r.name});
      if (res['ok'] == false && context.mounted) {
        messenger.showSnackBar(
            SnackBar(content: Text(staffErrorText(context, res))));
      }
    } catch (e) {
      if (context.mounted) {
        messenger.showSnackBar(
            SnackBar(content: Text(staffErrorText(context, e))));
      }
    }
    ref.invalidate(staffMyRequestsProvider);
  }

  Future<void> _new(BuildContext context, WidgetRef ref) async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const StaffNewRequestSheet(),
    );
    if (created == true) ref.invalidate(staffMyRequestsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(staffMyRequestsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'My requests', 'طلباتي'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _new(context, ref),
        icon: const Icon(Icons.add),
        label: Text(tr(context, 'New request', 'طلب جديد')),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(staffMyRequestsProvider);
          await ref.read(staffMyRequestsProvider.future).catchError((_) => <Never>[]);
        },
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                Text(staffErrorText(context, e), textAlign: TextAlign.center),
                TextButton(
                    onPressed: () => ref.invalidate(staffMyRequestsProvider),
                    child: Text(tr(context, 'Retry', 'حاول تاني'))),
              ]),
            ),
          ]),
          data: (rows) {
            if (rows.isEmpty) {
              return ListView(children: [
                Padding(
                  padding: const EdgeInsets.all(48),
                  child: Text(
                      tr(context, 'No requests yet.', 'مفيش طلبات لسه.'),
                      textAlign: TextAlign.center),
                ),
              ]);
            }
            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
              itemCount: rows.length,
              itemBuilder: (_, i) => _RequestCard(
                request: rows[i],
                onCancel: () => _cancel(context, ref, rows[i]),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.request, required this.onCancel});
  final StaffRequest request;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final color = staffRequestStatusColor(r.status);
    final title = r.isAdvance
        ? '${tr(context, 'Advance', 'سلفة')} · ${fmtAmount(r.amount)}'
        : '${tr(context, 'Day off', 'يوم إجازة')}'
            '${r.dayOffKind.isEmpty ? '' : ' · ${staffDayOffKindLabel(context, r.dayOffKind)}'}';
    final lines = <String>[
      if (!r.isAdvance && r.fromDate.isNotEmpty)
        r.toDate.isEmpty || r.toDate == r.fromDate
            ? r.fromDate
            : '${r.fromDate} → ${r.toDate}',
      if (r.isAdvance && r.salaryMonth.isNotEmpty)
        '${tr(context, 'Salary month', 'شهر المرتب')}: ${r.salaryMonth}',
      if (r.reason.isNotEmpty) r.reason,
      if (r.decisionNote.isNotEmpty)
        '${tr(context, 'Reply', 'الرد')}: ${r.decisionNote}',
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(title,
                    style: Theme.of(context).textTheme.titleSmall)),
            Chip(
              label: Text(staffRequestStatusLabel(context, r.status)),
              backgroundColor: color.withValues(alpha: .15),
              side: BorderSide.none,
              visualDensity: VisualDensity.compact,
            ),
          ]),
          if (lines.isNotEmpty) Text(lines.join('\n')),
          if (r.canCancel)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: onCancel,
                child: Text(tr(context, 'Cancel request', 'إلغاء الطلب')),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Bottom sheet: Advance or Day off. Pops `true` once the request was filed.
class StaffNewRequestSheet extends ConsumerStatefulWidget {
  const StaffNewRequestSheet({super.key});
  @override
  ConsumerState<StaffNewRequestSheet> createState() =>
      _StaffNewRequestSheetState();
}

class _StaffNewRequestSheetState extends ConsumerState<StaffNewRequestSheet> {
  bool _advance = true;
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  /// null = let the server suggest the salary month (pay-day rule).
  String? _month;
  DateTimeRange? _range;
  String _kind = 'Vacation';
  String? _error;
  bool _busy = false;

  static String _monthKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      initialDateRange: _range,
    );
    if (r != null) setState(() => _range = r);
  }

  Future<void> _submit() async {
    final api = ref.read(staffApiProvider);
    Future<Map<String, dynamic>> call;
    if (_advance) {
      final amount = num.tryParse(_amount.text.trim().replaceAll(',', '.'));
      if (amount == null || amount <= 0) {
        setState(() => _error = staffCodeText(context, 'INVALID_AMOUNT'));
        return;
      }
      if (_reason.text.trim().isEmpty) {
        setState(() => _error =
            tr(context, 'Write the reason.', 'اكتب السبب.'));
        return;
      }
      call = api.post('jarz_pos.api.staff.request_advance', {
        'amount': amount,
        'reason': _reason.text.trim(),
        if (_month != null) 'salary_month': _month,
      });
    } else {
      if (_range == null) {
        setState(() => _error = tr(
            context, 'Pick the dates.', 'اختار التواريخ.'));
        return;
      }
      call = api.post('jarz_pos.api.staff.request_day_off', {
        'from_date': _fmt(_range!.start),
        'to_date': _fmt(_range!.end),
        'kind': _kind,
        'reason': _reason.text.trim(),
      });
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await call;
      if (res['ok'] == false) {
        if (mounted) setState(() => _error = staffErrorText(context, res));
        return;
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = staffErrorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    // The server allows the current month and the 3 before it, never a future one.
    final months = [
      for (var i = 0; i < 4; i++) _monthKey(DateTime(now.year, now.month - i)),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                    value: true, label: Text(tr(context, 'Advance', 'سلفة'))),
                ButtonSegment(
                    value: false,
                    label: Text(tr(context, 'Day off', 'يوم إجازة'))),
              ],
              selected: {_advance},
              onSelectionChanged: (s) => setState(() {
                _advance = s.first;
                _error = null;
              }),
            ),
            const SizedBox(height: 12),
            if (_advance) ...[
              TextField(
                key: const Key('advance_amount'),
                controller: _amount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: tr(context, 'Amount', 'المبلغ'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _month,
                decoration: InputDecoration(
                  labelText: tr(context, 'Deduct from salary of', 'يتخصم من مرتب شهر'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem<String>(
                    value: null,
                    child: Text(tr(context, 'Automatic', 'تلقائي')),
                  ),
                  for (final m in months)
                    DropdownMenuItem(value: m, child: Text(m)),
                ],
                onChanged: (v) => setState(() => _month = v),
              ),
            ] else ...[
              OutlinedButton.icon(
                key: const Key('pick_dates'),
                onPressed: _pickRange,
                icon: const Icon(Icons.date_range),
                label: Text(_range == null
                    ? tr(context, 'Pick dates', 'اختار التواريخ')
                    : '${_fmt(_range!.start)} → ${_fmt(_range!.end)}'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _kind,
                decoration: InputDecoration(
                  labelText: tr(context, 'Kind', 'النوع'),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final k in const ['Vacation', 'Sick', 'Unpaid', 'Other'])
                    DropdownMenuItem(
                        value: k, child: Text(staffDayOffKindLabel(context, k))),
                ],
                onChanged: (v) => setState(() => _kind = v ?? _kind),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              key: const Key('request_reason'),
              controller: _reason,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: tr(context, 'Reason', 'السبب'),
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('submit_request'),
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(tr(context, 'Send request', 'ابعت الطلب')),
            ),
          ],
        ),
      ),
    );
  }
}
