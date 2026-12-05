import 'package:dio/dio.dart';
import 'package:jarz_pos/src/features/owner_loans/data/owner_loans_repository.dart';
import 'package:jarz_pos/src/features/owner_loans/models/owner_loan_models.dart';

/// In-memory stand-in for `OwnerLoansRepository`.
class FakeOwnerLoansRepository extends OwnerLoansRepository {
  FakeOwnerLoansRepository() : super(Dio());

  OwnerLoanOverview overview = OwnerLoanOverview.empty;
  Object? overviewError;
  Object? actionError;
  List<OwnerLoanEntry> allRows = const [];
  int overviewCalls = 0;
  final List<String> calls = [];

  @override
  Future<OwnerLoanOverview> fetchOverview() async {
    overviewCalls += 1;
    if (overviewError != null) throw overviewError!;
    return overview;
  }

  @override
  Future<OwnerLoanStatementPage> fetchStatement({
    OwnerLoanTerm? term,
    String? fromDate,
    String? toDate,
    int start = 0,
    int limit = 50,
  }) async {
    calls.add('statement:${term?.wire}:$start:$limit');
    final filtered =
        allRows.where((r) => term == null || r.term == term).toList();
    final page = filtered.skip(start).take(limit).toList();
    return OwnerLoanStatementPage(rows: page, totalCount: filtered.length);
  }

  @override
  Future<OwnerLoanMovementResult> repay({
    required double amount,
    required OwnerLoanTerm term,
    required String payingAccount,
    String? postingDate,
    String? remarks,
    String? idempotencyKey,
  }) async {
    calls.add('repay:$amount:${term.wire}:$payingAccount');
    if (actionError != null) throw actionError!;
    return const OwnerLoanMovementResult(journalEntry: 'JV-1');
  }

  @override
  Future<OwnerLoanMovementResult> deposit({
    required double amount,
    required OwnerLoanTerm term,
    required String receivingAccount,
    String? postingDate,
    String? remarks,
    String? idempotencyKey,
  }) async {
    calls.add('deposit:$amount:${term.wire}:$receivingAccount');
    if (actionError != null) throw actionError!;
    return const OwnerLoanMovementResult(journalEntry: 'JV-2');
  }

  @override
  Future<OwnerLoanMovementResult> move({
    required double amount,
    required OwnerLoanTerm fromTerm,
    String? postingDate,
    String? remarks,
    String? idempotencyKey,
  }) async {
    calls.add('move:$amount:${fromTerm.wire}');
    if (actionError != null) throw actionError!;
    return const OwnerLoanMovementResult(journalEntry: 'JV-3');
  }

  @override
  Future<void> cancelEntry({
    required String journalEntry,
    required String reason,
  }) async {
    calls.add('cancel:$journalEntry:$reason');
    if (actionError != null) throw actionError!;
  }
}

OwnerLoanOverview fakeOwnerLoanOverview({
  double short = 500,
  double long = 2000,
}) =>
    OwnerLoanOverview.fromJson({
      'success': true,
      'can_record': true,
      'company': 'JARZ',
      'lender_name_en': 'Abdelrahman',
      'lender_name_ar': 'عبدالرحمن',
      'short_term': {'account': 'Owner Loan - Short Term - J', 'balance': short},
      'long_term': {'account': 'Owner Loan - Long Term - J', 'balance': long},
      'total': short + long,
      'payment_options': [
        {
          'value': 'owner_loan:short',
          'term': 'short',
          'account': 'Owner Loan - Short Term - J',
          'balance': short,
        },
        {
          'value': 'owner_loan:long',
          'term': 'long',
          'account': 'Owner Loan - Long Term - J',
          'balance': long,
        },
      ],
      'cash_sources': [
        {
          'id': 'Cash - J',
          'account': 'Cash - J',
          'label': 'Cash',
          'label_en': 'Cash',
          'label_ar': 'الخزنة',
          'category': 'cash',
          'balance': 900,
        },
      ],
      'recent': [],
    });
