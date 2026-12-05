import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/owner_loans_repository.dart';
import '../models/owner_loan_models.dart';

/// The caller's owner-loan picture, cached for the session.
///
/// The side menu, the Purchase payment dialogs and the screen all read it, so
/// one fetch answers "is this user a recorder?" for all of them. A failed call
/// is an error here and `false` for the menu: the entry simply stays hidden.
final ownerLoanOverviewProvider = FutureProvider<OwnerLoanOverview>((ref) {
  return ref.watch(ownerLoansRepositoryProvider).fetchOverview();
});

/// Whether the side menu offers Owner loans: only on an explicit
/// `can_record: true` from the server.
final ownerLoanMenuVisibleProvider = Provider<bool>((ref) {
  return ref.watch(ownerLoanOverviewProvider).maybeWhen(
        data: (o) => o.canRecord,
        orElse: () => false,
      );
});

/// Force a fresh overview; on failure fall back to the last one seen (the
/// server still enforces every rule, so a stale pre-check is only a hint).
Future<OwnerLoanOverview?> refreshOwnerLoanOverview(WidgetRef ref) async {
  try {
    return await ref
        .refresh(ownerLoanOverviewProvider.future)
        .timeout(const Duration(seconds: 10));
  } catch (_) {
    return ref.read(ownerLoanOverviewProvider).valueOrNull;
  }
}

// ── Statement ───────────────────────────────────────────────────────────

class OwnerLoanStatementState {
  final bool isLoading;
  final bool isLoadingMore;
  final Object? error;
  final OwnerLoanTerm? term; // null = All
  final List<OwnerLoanEntry> rows;
  final int totalCount;

  const OwnerLoanStatementState({
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.term,
    this.rows = const [],
    this.totalCount = 0,
  });

  bool get hasMore => rows.length < totalCount;

  OwnerLoanStatementState copyWith({
    bool? isLoading,
    bool? isLoadingMore,
    Object? error,
    bool clearError = false,
    OwnerLoanTerm? term,
    bool clearTerm = false,
    List<OwnerLoanEntry>? rows,
    int? totalCount,
  }) {
    return OwnerLoanStatementState(
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: clearError ? null : (error ?? this.error),
      term: clearTerm ? null : (term ?? this.term),
      rows: rows ?? this.rows,
      totalCount: totalCount ?? this.totalCount,
    );
  }
}

final ownerLoanStatementProvider = StateNotifierProvider.autoDispose<
    OwnerLoanStatementNotifier, OwnerLoanStatementState>((ref) {
  final repo = ref.watch(ownerLoansRepositoryProvider);
  return OwnerLoanStatementNotifier(repo)..load();
});

class OwnerLoanStatementNotifier extends StateNotifier<OwnerLoanStatementState> {
  final OwnerLoansRepository _repository;
  static const pageSize = 50;

  // A term change mid-load starts a new load; the old reply is dropped.
  int _token = 0;

  OwnerLoanStatementNotifier(this._repository)
      : super(const OwnerLoanStatementState());

  /// Loads the first page of the current filter (also the pull-to-refresh).
  Future<void> load() async {
    final token = ++_token;
    state = state.copyWith(isLoading: true, isLoadingMore: false, clearError: true);
    try {
      final page = await _repository.fetchStatement(
        term: state.term,
        start: 0,
        limit: pageSize,
      );
      if (!mounted || token != _token) return;
      state = state.copyWith(
        isLoading: false,
        rows: page.rows,
        totalCount: page.totalCount,
      );
    } catch (e) {
      if (!mounted || token != _token) return;
      state = state.copyWith(isLoading: false, error: e);
    }
  }

  Future<void> loadMore() async {
    if (state.isLoading || state.isLoadingMore || !state.hasMore) return;
    final token = _token;
    state = state.copyWith(isLoadingMore: true, clearError: true);
    try {
      final page = await _repository.fetchStatement(
        term: state.term,
        start: state.rows.length,
        limit: pageSize,
      );
      if (!mounted || token != _token) return;
      state = state.copyWith(
        isLoadingMore: false,
        rows: [...state.rows, ...page.rows],
        totalCount: page.totalCount,
      );
    } catch (e) {
      if (!mounted || token != _token) return;
      state = state.copyWith(isLoadingMore: false, error: e);
    }
  }

  Future<void> setTerm(OwnerLoanTerm? term) async {
    if (term == state.term) return;
    state = term == null
        ? state.copyWith(clearTerm: true, rows: const [], totalCount: 0)
        : state.copyWith(term: term, rows: const [], totalCount: 0);
    await load();
  }
}

// ── Mutations ───────────────────────────────────────────────────────────

class OwnerLoanActionsState {
  final bool isSubmitting;
  const OwnerLoanActionsState({this.isSubmitting = false});
}

final ownerLoanActionsProvider =
    StateNotifierProvider<OwnerLoanActionsNotifier, OwnerLoanActionsState>(
        (ref) {
  final repo = ref.watch(ownerLoansRepositoryProvider);
  return OwnerLoanActionsNotifier(repo, () {
    ref.invalidate(ownerLoanOverviewProvider);
    if (ref.exists(ownerLoanStatementProvider)) {
      ref.read(ownerLoanStatementProvider.notifier).load();
    }
  });
});

/// Every method rethrows so the screen can hand the original exception to the
/// shared error presenter (it needs the `DioException` itself).
class OwnerLoanActionsNotifier extends StateNotifier<OwnerLoanActionsState> {
  final OwnerLoansRepository _repository;
  final void Function() _onChanged;

  OwnerLoanActionsNotifier(this._repository, this._onChanged)
      : super(const OwnerLoanActionsState());

  Future<T> _run<T>(Future<T> Function() call) async {
    state = const OwnerLoanActionsState(isSubmitting: true);
    try {
      final result = await call();
      _onChanged();
      return result;
    } finally {
      if (mounted) state = const OwnerLoanActionsState();
    }
  }

  Future<OwnerLoanMovementResult> repay({
    required double amount,
    required OwnerLoanTerm term,
    required String payingAccount,
    String? postingDate,
    String? remarks,
    String? idempotencyKey,
  }) =>
      _run(() => _repository.repay(
            amount: amount,
            term: term,
            payingAccount: payingAccount,
            postingDate: postingDate,
            remarks: remarks,
            idempotencyKey: idempotencyKey,
          ));

  Future<OwnerLoanMovementResult> deposit({
    required double amount,
    required OwnerLoanTerm term,
    required String receivingAccount,
    String? postingDate,
    String? remarks,
    String? idempotencyKey,
  }) =>
      _run(() => _repository.deposit(
            amount: amount,
            term: term,
            receivingAccount: receivingAccount,
            postingDate: postingDate,
            remarks: remarks,
            idempotencyKey: idempotencyKey,
          ));

  Future<OwnerLoanMovementResult> move({
    required double amount,
    required OwnerLoanTerm fromTerm,
    String? postingDate,
    String? remarks,
    String? idempotencyKey,
  }) =>
      _run(() => _repository.move(
            amount: amount,
            fromTerm: fromTerm,
            postingDate: postingDate,
            remarks: remarks,
            idempotencyKey: idempotencyKey,
          ));

  Future<void> cancelEntry({
    required String journalEntry,
    required String reason,
  }) =>
      _run(() => _repository.cancelEntry(
            journalEntry: journalEntry,
            reason: reason,
          ));
}
