import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/owner_loans/data/owner_loans_repository.dart';
import 'package:jarz_pos/src/features/owner_loans/models/owner_loan_models.dart';
import 'package:jarz_pos/src/features/owner_loans/state/owner_loans_notifier.dart';

import 'fake_owner_loans_repository.dart';

OwnerLoanEntry _row(int i, OwnerLoanTerm term) => OwnerLoanEntry(
      voucherNo: 'JV-$i',
      term: term,
      kind: OwnerLoanEntryKind.purchase,
      borrowed: i.toDouble(),
    );

void main() {
  late FakeOwnerLoansRepository repo;
  late ProviderContainer container;

  setUp(() {
    repo = FakeOwnerLoansRepository();
    container = ProviderContainer(overrides: [
      ownerLoansRepositoryProvider.overrideWithValue(repo),
    ]);
  });

  tearDown(() => container.dispose());

  group('ownerLoanMenuVisibleProvider', () {
    test('should show the menu only for a recorder', () async {
      repo.overview = fakeOwnerLoanOverview();
      await container.read(ownerLoanOverviewProvider.future);

      expect(container.read(ownerLoanMenuVisibleProvider), isTrue);
    });

    test('should hide the menu when can_record is false', () async {
      await container.read(ownerLoanOverviewProvider.future);

      expect(container.read(ownerLoanMenuVisibleProvider), isFalse);
    });

    test('should hide the menu while loading and after a failed call', () async {
      expect(container.read(ownerLoanMenuVisibleProvider), isFalse);
      repo.overviewError = Exception('boom');
      container.invalidate(ownerLoanOverviewProvider);
      await expectLater(
        container.read(ownerLoanOverviewProvider.future),
        throwsException,
      );

      expect(container.read(ownerLoanMenuVisibleProvider), isFalse);
    });
  });

  group('ownerLoanStatementProvider', () {
    test('should load the first page and page further on loadMore', () async {
      repo.allRows = [for (var i = 1; i <= 60; i++) _row(i, OwnerLoanTerm.short)];
      final sub = container.listen(ownerLoanStatementProvider, (_, _) {});
      final notifier = container.read(ownerLoanStatementProvider.notifier);
      await notifier.load();

      expect(container.read(ownerLoanStatementProvider).rows, hasLength(50));
      expect(container.read(ownerLoanStatementProvider).hasMore, isTrue);

      await notifier.loadMore();

      expect(container.read(ownerLoanStatementProvider).rows, hasLength(60));
      expect(container.read(ownerLoanStatementProvider).hasMore, isFalse);
      sub.close();
    });

    test('should refetch from the start when the term filter changes', () async {
      repo.allRows = [
        _row(1, OwnerLoanTerm.short),
        _row(2, OwnerLoanTerm.long),
        _row(3, OwnerLoanTerm.long),
      ];
      final sub = container.listen(ownerLoanStatementProvider, (_, _) {});
      final notifier = container.read(ownerLoanStatementProvider.notifier);
      await notifier.load();

      await notifier.setTerm(OwnerLoanTerm.long);

      final state = container.read(ownerLoanStatementProvider);
      expect(state.term, OwnerLoanTerm.long);
      expect(state.rows.map((r) => r.voucherNo), ['JV-2', 'JV-3']);
      expect(repo.calls.last, 'statement:long:0:50');

      await notifier.setTerm(null);

      expect(container.read(ownerLoanStatementProvider).rows, hasLength(3));
      sub.close();
    });
  });

  group('ownerLoanActionsProvider', () {
    test('should call the repository and refresh the overview', () async {
      repo.overview = fakeOwnerLoanOverview();
      await container.read(ownerLoanOverviewProvider.future);
      final before = repo.overviewCalls;
      final sub = container.listen(ownerLoanOverviewProvider, (_, _) {});

      await container.read(ownerLoanActionsProvider.notifier).repay(
            amount: 100,
            term: OwnerLoanTerm.short,
            payingAccount: 'Cash - J',
          );
      await container.read(ownerLoanOverviewProvider.future);

      expect(repo.calls, contains('repay:100.0:short:Cash - J'));
      expect(repo.overviewCalls, greaterThan(before));
      sub.close();
    });

    test('should rethrow the failure and leave the submitting flag off', () async {
      repo.actionError = Exception('refused');

      await expectLater(
        container.read(ownerLoanActionsProvider.notifier).move(
              amount: 5,
              fromTerm: OwnerLoanTerm.long,
            ),
        throwsException,
      );

      expect(container.read(ownerLoanActionsProvider).isSubmitting, isFalse);
    });
  });
}
