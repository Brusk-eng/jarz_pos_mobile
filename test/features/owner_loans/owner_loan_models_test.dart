import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/owner_loans/models/owner_loan_models.dart';

import 'fake_owner_loans_repository.dart';

void main() {
  group('OwnerLoanOverview.fromJson', () {
    test('should return the empty overview for a non-recorder', () {
      final o = OwnerLoanOverview.fromJson({'success': true, 'can_record': false});

      expect(o.canRecord, isFalse);
      expect(o.paymentOptions, isEmpty);
      expect(o.total, 0);
    });

    test('should treat a missing can_record as not a recorder', () {
      expect(OwnerLoanOverview.fromJson(const {}).canRecord, isFalse);
    });

    test('should parse balances, options and cash sources for a recorder', () {
      final o = fakeOwnerLoanOverview(short: 500, long: 2000);

      expect(o.canRecord, isTrue);
      expect(o.shortTerm.balance, 500);
      expect(o.longTerm.account, 'Owner Loan - Long Term - J');
      expect(o.total, 2500);
      expect(o.paymentOptions.map((e) => e.value),
          ['owner_loan:short', 'owner_loan:long']);
      expect(o.paymentOptions.first.term, OwnerLoanTerm.short);
      expect(o.cashSources.single.account, 'Cash - J');
      expect(o.lenderName('ar'), 'عبدالرحمن');
      expect(o.lenderName('en'), 'Abdelrahman');
    });

    test('should accept string balances and drop unknown option values', () {
      final o = OwnerLoanOverview.fromJson({
        'can_record': 1,
        'short_term': {'account': 'S', 'balance': '12.5'},
        'long_term': {'account': 'L', 'balance': null},
        'payment_options': [
          {'value': 'owner_loan:short', 'balance': '12.5'},
          {'value': 'owner_loan:weird'},
          {'value': 'cash'},
        ],
      });

      expect(o.shortTerm.balance, 12.5);
      expect(o.total, 12.5);
      expect(o.paymentOptions.map((e) => e.value), ['owner_loan:short']);
      expect(o.paymentOptions.single.term, OwnerLoanTerm.short);
    });
  });

  group('OwnerLoanEntry.fromJson', () {
    test('should parse a cancellable repayment row', () {
      final e = OwnerLoanEntry.fromJson({
        'posting_date': '2026-12-05',
        'voucher_type': 'Journal Entry',
        'voucher_no': 'ACC-JV-1',
        'term': 'short',
        'kind': 'repayment',
        'borrowed': 0,
        'repaid': '300',
        'remarks': 'back to Abdelrahman',
        'counterpart_label': 'Cash',
        'can_cancel': 1,
      });

      expect(e.kind, OwnerLoanEntryKind.repayment);
      expect(e.net, -300);
      expect(e.canCancel, isTrue);
      expect(e.term, OwnerLoanTerm.short);
    });

    test('should map an unknown kind to other and default can_cancel to false', () {
      final e = OwnerLoanEntry.fromJson({'kind': 'brand_new', 'borrowed': 10});

      expect(e.kind, OwnerLoanEntryKind.other);
      expect(e.canCancel, isFalse);
      expect(e.net, 10);
    });
  });

  group('OwnerLoanStatementPage.fromJson', () {
    test('should fall back to the row count when total_count is missing', () {
      final p = OwnerLoanStatementPage.fromJson({
        'rows': [
          {'kind': 'purchase'},
          {'kind': 'expense'},
        ],
      });

      expect(p.totalCount, 2);
    });
  });

  group('payment option helpers', () {
    test('should recognise only the two owner-loan options', () {
      expect(isOwnerLoanPaymentOption('owner_loan:short'), isTrue);
      expect(isOwnerLoanPaymentOption('owner_loan:long'), isTrue);
      expect(isOwnerLoanPaymentOption('owner_loan:x'), isFalse);
      expect(isOwnerLoanPaymentOption('custody:CUST-1'), isFalse);
      expect(isOwnerLoanPaymentOption(null), isFalse);
      expect(OwnerLoanTerm.long.paymentOption, 'owner_loan:long');
    });
  });
}
