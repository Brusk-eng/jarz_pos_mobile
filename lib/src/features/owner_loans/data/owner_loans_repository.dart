import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/dio_provider.dart';
import '../models/owner_loan_models.dart';

final ownerLoansRepositoryProvider = Provider<OwnerLoansRepository>((ref) {
  return OwnerLoansRepository(ref.watch(dioProvider));
});

/// HTTP access to `jarz_pos.api.owner_loans.*`.
class OwnerLoansRepository {
  final Dio _dio;
  OwnerLoansRepository(this._dio);

  Future<OwnerLoanOverview> fetchOverview() async {
    final message = await _post(ApiEndpoints.ownerLoanOverview, const {});
    return OwnerLoanOverview.fromJson(message);
  }

  Future<OwnerLoanStatementPage> fetchStatement({
    OwnerLoanTerm? term,
    String? fromDate,
    String? toDate,
    int start = 0,
    int limit = 50,
  }) async {
    final message = await _post(ApiEndpoints.ownerLoanStatement, {
      if (term != null) 'term': term.wire,
      if (fromDate != null) 'from_date': fromDate,
      if (toDate != null) 'to_date': toDate,
      'start': start,
      'limit': limit,
    });
    return OwnerLoanStatementPage.fromJson(message);
  }

  Future<OwnerLoanMovementResult> repay({
    required double amount,
    required OwnerLoanTerm term,
    required String payingAccount,
    String? postingDate,
    String? remarks,
    String? idempotencyKey,
  }) async {
    final message = await _post(ApiEndpoints.ownerLoanRepay, {
      'amount': amount,
      'term': term.wire,
      'paying_account': payingAccount,
      ..._common(postingDate, remarks, idempotencyKey),
    });
    return OwnerLoanMovementResult.fromJson(message);
  }

  Future<OwnerLoanMovementResult> deposit({
    required double amount,
    required OwnerLoanTerm term,
    required String receivingAccount,
    String? postingDate,
    String? remarks,
    String? idempotencyKey,
  }) async {
    final message = await _post(ApiEndpoints.ownerLoanDeposit, {
      'amount': amount,
      'term': term.wire,
      'receiving_account': receivingAccount,
      ..._common(postingDate, remarks, idempotencyKey),
    });
    return OwnerLoanMovementResult.fromJson(message);
  }

  Future<OwnerLoanMovementResult> move({
    required double amount,
    required OwnerLoanTerm fromTerm,
    String? postingDate,
    String? remarks,
    String? idempotencyKey,
  }) async {
    final message = await _post(ApiEndpoints.ownerLoanMove, {
      'amount': amount,
      'from_term': fromTerm.wire,
      ..._common(postingDate, remarks, idempotencyKey),
    });
    return OwnerLoanMovementResult.fromJson(message);
  }

  Future<void> cancelEntry({
    required String journalEntry,
    required String reason,
  }) async {
    await _post(ApiEndpoints.ownerLoanCancel, {
      'journal_entry': journalEntry,
      'reason': reason.trim(),
    });
  }

  Map<String, dynamic> _common(
    String? postingDate,
    String? remarks,
    String? idempotencyKey,
  ) =>
      {
        if (postingDate != null) 'posting_date': postingDate,
        if (remarks != null && remarks.trim().isNotEmpty)
          'remarks': remarks.trim(),
        if (idempotencyKey != null) 'idempotency_key': idempotencyKey,
      };

  /// Frappe wraps a whitelisted method's return in `{"message": ...}`.
  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    final response = await _dio.post(endpoint, data: body);
    final payload = response.data;
    if (payload is Map && payload['message'] is Map) {
      return Map<String, dynamic>.from(payload['message'] as Map);
    }
    if (payload is Map) return Map<String, dynamic>.from(payload);
    return const {};
  }
}
