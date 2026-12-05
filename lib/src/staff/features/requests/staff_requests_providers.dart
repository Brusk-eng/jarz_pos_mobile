import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';
import '../tasks/staff_json.dart';

const staffAdvanceDoctype = 'Employee Advance';
const staffDayOffDoctype = 'Jarz Day Off Request';

/// Normalised request row. Tolerates the unified `get_my_requests` list using
/// either `doctype` or `kind` to tell the two types apart.
class StaffRequest {
  StaffRequest(this.raw);
  final Map<String, dynamic> raw;

  String get name => str(raw['name']);
  String get status => pick(raw, ['status', 'workflow_state'], 'Pending');
  String get doctype => pick(raw, ['doctype', 'request_doctype']);
  bool get isAdvance {
    final d = doctype.toLowerCase();
    final k = pick(raw, ['type', 'request_type', 'kind']).toLowerCase();
    if (d.contains('advance') || k == 'advance') return true;
    if (d.contains('day') || k == 'day_off' || k == 'day off') return false;
    return raw['amount'] != null || raw['advance_amount'] != null;
  }

  String get effectiveDoctype =>
      doctype.isNotEmpty ? doctype : (isAdvance ? staffAdvanceDoctype : staffDayOffDoctype);
  num? get amount => numOf(raw['amount'] ?? raw['advance_amount']);
  String get reason => pick(raw, ['reason', 'purpose']);
  String get fromDate => dateOnly(str(raw['from_date']));
  String get toDate => dateOnly(str(raw['to_date']));
  String get dayOffKind => pick(raw, ['day_off_kind', 'leave_kind']);
  String get salaryMonth => str(raw['salary_month']);
  String get decisionNote => pick(raw, ['decision_note', 'note']);
  /// Drafts a manager already tied to a drawer need no account at approval.
  bool get needsPayingAccount => !raw.containsKey('needs_paying_account') ||
      boolOf(raw['needs_paying_account']);
  String get employeeName => pick(raw, ['employee_name', 'employee']);
  bool get isPending {
    final s = status.toLowerCase();
    return s == 'pending' || s == 'draft' || s == 'requested';
  }

  bool get canCancel =>
      raw.containsKey('can_cancel') ? boolOf(raw['can_cancel']) : isPending;
}

/// Turns a returned `{ok:false, code, message}` into a thrown [StaffApiException].
void throwIfRefused(Map<String, dynamic> res) {
  if (res['ok'] == false) {
    throw StaffApiException(
      '${res['code'] ?? 'OTHER'}',
      '${res['message'] ?? 'Request failed.'}',
    );
  }
}

List<StaffRequest> parseRequests(Map<String, dynamic> res) {
  final list = res['requests'] ?? res['rows'] ?? res['items'];
  final out = <StaffRequest>[];
  if (list is List) {
    out.addAll(asMapList(list).map(StaffRequest.new));
  } else {
    for (final a in asMapList(res['advances'])) {
      out.add(StaffRequest({'doctype': staffAdvanceDoctype, ...a}));
    }
    for (final d in asMapList(res['day_off'] ?? res['day_offs'])) {
      out.add(StaffRequest({'doctype': staffDayOffDoctype, ...d}));
    }
  }
  return out;
}

final staffMyRequestsProvider =
    FutureProvider.autoDispose<List<StaffRequest>>((ref) async {
  final res =
      await ref.watch(staffApiProvider).get('jarz_pos.api.staff.get_my_requests');
  throwIfRefused(res);
  return parseRequests(res);
});

String staffRequestStatusLabel(BuildContext c, String status) {
  switch (status.toLowerCase()) {
    case 'pending':
    case 'draft':
    case 'requested':
      return tr(c, 'Pending', 'مستني الرد');
    case 'approved':
    case 'paid':
      return tr(c, 'Approved', 'اتوافق عليه');
    case 'rejected':
      return tr(c, 'Rejected', 'اترفض');
    case 'cancelled':
    case 'canceled':
      return tr(c, 'Cancelled', 'اتلغى');
  }
  return status;
}

Color staffRequestStatusColor(String status) {
  switch (status.toLowerCase()) {
    case 'approved':
    case 'paid':
      return Colors.green;
    case 'rejected':
      return Colors.red;
    case 'cancelled':
    case 'canceled':
      return Colors.grey;
  }
  return Colors.orange;
}

String staffDayOffKindLabel(BuildContext c, String kind) {
  switch (kind) {
    case 'Vacation':
      return tr(c, 'Vacation', 'إجازة');
    case 'Sick':
      return tr(c, 'Sick', 'مرضي');
    case 'Unpaid':
      return tr(c, 'Unpaid', 'بدون مرتب');
    case 'Other':
      return tr(c, 'Other', 'حاجة تانية');
  }
  return kind;
}
