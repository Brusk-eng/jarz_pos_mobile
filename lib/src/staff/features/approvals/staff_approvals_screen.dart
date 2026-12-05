import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';
import '../requests/staff_error_text.dart';
import '../requests/staff_requests_providers.dart';
import '../tasks/staff_json.dart';

final staffPendingRequestsProvider =
    FutureProvider.autoDispose<List<StaffRequest>>((ref) async {
  final res = await ref
      .watch(staffApiProvider)
      .get('jarz_pos.api.staff.get_pending_requests');
  throwIfRefused(res);
  return parseRequests(res);
});

/// `[{name, label}]` from `{accounts:[..]}`; entries may be maps or strings.
final staffPayingAccountsProvider =
    FutureProvider.autoDispose<List<({String name, String label})>>((ref) async {
  final res = await ref
      .watch(staffApiProvider)
      .get('jarz_pos.api.staff.get_paying_accounts');
  throwIfRefused(res);
  final raw = res['accounts'] ?? res['rows'] ?? const [];
  final out = <({String name, String label})>[];
  if (raw is List) {
    for (final a in raw) {
      if (a is Map) {
        final m = asMap(a);
        final name = pick(m, ['account', 'id', 'name']);
        if (name.isEmpty) continue;
        out.add((name: name, label: pick(m, ['label', 'account_name'], name)));
      } else if (a != null) {
        out.add((name: a.toString(), label: a.toString()));
      }
    }
  }
  return out;
});

/// Approver only: pending advances + day-off requests.
class StaffApprovalsScreen extends ConsumerWidget {
  const StaffApprovalsScreen({super.key});

  Future<void> _decide(
      BuildContext context, WidgetRef ref, StaffRequest r) async {
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => StaffDecisionSheet(request: r),
    );
    if (done == true) ref.invalidate(staffPendingRequestsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(staffPendingRequestsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Approvals', 'الموافقات'))),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(staffPendingRequestsProvider);
          await ref
              .read(staffPendingRequestsProvider.future)
              .catchError((_) => <Never>[]);
        },
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                Text(staffErrorText(context, e), textAlign: TextAlign.center),
                TextButton(
                    onPressed: () => ref.invalidate(staffPendingRequestsProvider),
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
                      tr(context, 'Nothing waiting for you.',
                          'مفيش حاجة مستنياك.'),
                      textAlign: TextAlign.center),
                ),
              ]);
            }
            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final r = rows[i];
                final detail = <String>[
                  if (!r.isAdvance && r.fromDate.isNotEmpty)
                    r.toDate.isEmpty || r.toDate == r.fromDate
                        ? r.fromDate
                        : '${r.fromDate} → ${r.toDate}',
                  if (r.isAdvance && r.salaryMonth.isNotEmpty)
                    '${tr(context, 'Salary month', 'شهر المرتب')}: ${r.salaryMonth}',
                  if (r.reason.isNotEmpty) r.reason,
                ];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: Icon(r.isAdvance
                        ? Icons.payments_outlined
                        : Icons.beach_access_outlined),
                    title: Text(
                        '${r.employeeName} · ${r.isAdvance ? '${tr(context, 'Advance', 'سلفة')} ${fmtAmount(r.amount)}' : tr(context, 'Day off', 'يوم إجازة')}'),
                    subtitle: detail.isEmpty ? null : Text(detail.join('\n')),
                    isThreeLine: detail.length > 1,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _decide(context, ref, r),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Approve / reject with a note; advances also need the paying account.
class StaffDecisionSheet extends ConsumerStatefulWidget {
  const StaffDecisionSheet({super.key, required this.request});
  final StaffRequest request;
  @override
  ConsumerState<StaffDecisionSheet> createState() => _StaffDecisionSheetState();
}

class _StaffDecisionSheetState extends ConsumerState<StaffDecisionSheet> {
  final _note = TextEditingController();
  String? _account;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _decide(bool approve) async {
    final r = widget.request;
    if (approve && r.isAdvance && r.needsPayingAccount && (_account == null || _account!.isEmpty)) {
      setState(() => _error = staffCodeText(context, 'PAYING_ACCOUNT_REQUIRED'));
      return;
    }
    if (!approve && _note.text.trim().isEmpty) {
      setState(() => _error = tr(context, 'Write the reason for rejecting.',
          'اكتب سبب الرفض.'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await ref.read(staffApiProvider).post(
        'jarz_pos.api.staff.decide_request',
        {
          'doctype': r.effectiveDoctype,
          'name': r.name,
          'approve': approve,
          if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
          if (approve && r.isAdvance && r.needsPayingAccount && _account != null)
            'paying_account': _account,
        },
      );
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
    final r = widget.request;
    final accounts =
        r.isAdvance && r.needsPayingAccount
            ? ref.watch(staffPayingAccountsProvider)
            : null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${r.employeeName} · ${r.isAdvance ? '${tr(context, 'Advance', 'سلفة')} ${fmtAmount(r.amount)}' : tr(context, 'Day off', 'يوم إجازة')}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (r.reason.isNotEmpty) Text(r.reason),
            const SizedBox(height: 12),
            if (accounts != null)
              accounts.when(
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => Text(staffErrorText(context, e)),
                data: (list) => DropdownButtonFormField<String>(
                  key: const Key('paying_account'),
                  initialValue: _account,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: tr(context, 'Paid from account', 'يتدفع من حساب'),
                    border: const OutlineInputBorder(),
                  ),
                  items: [
                    for (final a in list)
                      DropdownMenuItem(value: a.name, child: Text(a.label)),
                  ],
                  onChanged: (v) => setState(() => _account = v),
                ),
              ),
            if (accounts != null) const SizedBox(height: 12),
            TextField(
              key: const Key('decision_note'),
              controller: _note,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: tr(context, 'Note', 'ملاحظة'),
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
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('reject_btn'),
                  onPressed: _busy ? null : () => _decide(false),
                  child: Text(tr(context, 'Reject', 'ارفض')),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  key: const Key('approve_btn'),
                  onPressed: _busy ? null : () => _decide(true),
                  child: Text(tr(context, 'Approve', 'وافق')),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
