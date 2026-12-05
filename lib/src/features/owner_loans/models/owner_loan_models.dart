import '../../cash_custody/models/cash_custody_models.dart'
    show custodyParseBool, custodyParseDouble, custodyParseNullableString;
import '../../expenses/models/expense_models.dart'
    show ExpensePaymentSource, localizedExpenseLabel;

/// The two kinds of owner loan. Wire values are the `term` the API takes.
enum OwnerLoanTerm {
  short('short'),
  long('long');

  const OwnerLoanTerm(this.wire);
  final String wire;

  /// The `payment_option` string purchases and supplier payments accept.
  String get paymentOption => 'owner_loan:$wire';

  OwnerLoanTerm get other => this == short ? long : short;

  static OwnerLoanTerm? tryParse(dynamic value) {
    final text = value?.toString().trim().toLowerCase();
    for (final t in values) {
      if (t.wire == text) return t;
    }
    return null;
  }
}

const String ownerLoanOptionPrefix = 'owner_loan:';

/// Whether [option] is `owner_loan:short` or `owner_loan:long`.
bool isOwnerLoanPaymentOption(String? option) {
  if (option == null || !option.startsWith(ownerLoanOptionPrefix)) return false;
  return OwnerLoanTerm.tryParse(option.substring(ownerLoanOptionPrefix.length)) !=
      null;
}

Map<String, dynamic> _asMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Map<String, dynamic>> _asMapList(dynamic value) => value is List
    ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];

/// One term's ledger account and what the company owes on it.
class OwnerLoanBalance {
  final String account;
  final double balance;

  const OwnerLoanBalance({this.account = '', this.balance = 0});

  factory OwnerLoanBalance.fromJson(dynamic json) {
    final map = _asMap(json);
    return OwnerLoanBalance(
      account: (map['account'] ?? '').toString(),
      balance: custodyParseDouble(map['balance']),
    );
  }
}

/// A payment-dialog option (`owner_loan:short` / `owner_loan:long`).
class OwnerLoanOption {
  final String value;
  final OwnerLoanTerm? term;
  final String account;
  final String? labelEn;
  final String? labelAr;
  final double balance;

  const OwnerLoanOption({
    required this.value,
    this.term,
    this.account = '',
    this.labelEn,
    this.labelAr,
    this.balance = 0,
  });

  String localizedLabel(String languageCode) => localizedExpenseLabel(
        languageCode: languageCode,
        fallbackLabel: value,
        englishLabel: labelEn,
        arabicLabel: labelAr,
      );

  factory OwnerLoanOption.fromJson(Map<String, dynamic> json) {
    final value = (json['value'] ?? '').toString().trim();
    return OwnerLoanOption(
      value: value,
      term: OwnerLoanTerm.tryParse(json['term']) ??
          (isOwnerLoanPaymentOption(value)
              ? OwnerLoanTerm.tryParse(
                  value.substring(ownerLoanOptionPrefix.length))
              : null),
      account: (json['account'] ?? '').toString(),
      labelEn: custodyParseNullableString(json['label_en']),
      labelAr: custodyParseNullableString(json['label_ar']),
      balance: custodyParseDouble(json['balance']),
    );
  }

  /// Parses a list, dropping rows whose value is not a known owner-loan option.
  static List<OwnerLoanOption> parseList(dynamic json) => [
        for (final row in _asMapList(json))
          if (isOwnerLoanPaymentOption(
              (row['value'] ?? '').toString().trim()))
            OwnerLoanOption.fromJson(row),
      ];
}

enum OwnerLoanEntryKind {
  purchase,
  supplierPayment,
  expense,
  repayment,
  deposit,
  move,
  other;

  static OwnerLoanEntryKind parse(dynamic value) {
    switch (value?.toString().trim().toLowerCase()) {
      case 'purchase':
        return purchase;
      case 'supplier_payment':
        return supplierPayment;
      case 'expense':
        return expense;
      case 'repayment':
        return repayment;
      case 'deposit':
        return deposit;
      case 'move':
        return move;
      default:
        return other;
    }
  }
}

/// One statement row. `borrowed` = the company owes more; `repaid` = less.
class OwnerLoanEntry {
  final String? postingDate;
  final String? voucherType;
  final String? voucherNo;
  final OwnerLoanTerm? term;
  final OwnerLoanEntryKind kind;
  final double borrowed;
  final double repaid;
  final String? remarks;
  final String? counterpartLabel;
  final bool canCancel;

  const OwnerLoanEntry({
    this.postingDate,
    this.voucherType,
    this.voucherNo,
    this.term,
    this.kind = OwnerLoanEntryKind.other,
    this.borrowed = 0,
    this.repaid = 0,
    this.remarks,
    this.counterpartLabel,
    this.canCancel = false,
  });

  /// Positive when the company owes more after this row.
  double get net => borrowed - repaid;

  factory OwnerLoanEntry.fromJson(Map<String, dynamic> json) {
    return OwnerLoanEntry(
      postingDate: custodyParseNullableString(json['posting_date']),
      voucherType: custodyParseNullableString(json['voucher_type']),
      voucherNo: custodyParseNullableString(json['voucher_no']),
      term: OwnerLoanTerm.tryParse(json['term']),
      kind: OwnerLoanEntryKind.parse(json['kind']),
      borrowed: custodyParseDouble(json['borrowed']),
      repaid: custodyParseDouble(json['repaid']),
      remarks: custodyParseNullableString(json['remarks']),
      counterpartLabel: custodyParseNullableString(json['counterpart_label']),
      canCancel: custodyParseBool(json['can_cancel']),
    );
  }
}

/// `get_owner_loan_overview`. A non-recorder gets only `can_record: false`.
class OwnerLoanOverview {
  final bool canRecord;
  final String? company;
  final String lenderNameEn;
  final String lenderNameAr;
  final OwnerLoanBalance shortTerm;
  final OwnerLoanBalance longTerm;
  final double total;
  final List<OwnerLoanOption> paymentOptions;
  final List<ExpensePaymentSource> cashSources;
  final List<OwnerLoanEntry> recent;

  const OwnerLoanOverview({
    this.canRecord = false,
    this.company,
    this.lenderNameEn = '',
    this.lenderNameAr = '',
    this.shortTerm = const OwnerLoanBalance(),
    this.longTerm = const OwnerLoanBalance(),
    this.total = 0,
    this.paymentOptions = const [],
    this.cashSources = const [],
    this.recent = const [],
  });

  static const empty = OwnerLoanOverview();

  OwnerLoanBalance balanceOf(OwnerLoanTerm term) =>
      term == OwnerLoanTerm.short ? shortTerm : longTerm;

  /// The lender's name in the reader's language.
  String lenderName(String languageCode) => localizedExpenseLabel(
        languageCode: languageCode,
        fallbackLabel: lenderNameEn.isNotEmpty ? lenderNameEn : lenderNameAr,
        englishLabel: lenderNameEn,
        arabicLabel: lenderNameAr,
      );

  factory OwnerLoanOverview.fromJson(Map<String, dynamic> json) {
    final canRecord = custodyParseBool(json['can_record']);
    // Fail closed: a payload that says `true` but carries nothing else is
    // still a recorder, but we never invent options from missing data.
    if (!canRecord) return empty;
    final short = OwnerLoanBalance.fromJson(json['short_term']);
    final long = OwnerLoanBalance.fromJson(json['long_term']);
    return OwnerLoanOverview(
      canRecord: true,
      company: custodyParseNullableString(json['company']),
      lenderNameEn: (json['lender_name_en'] ?? '').toString(),
      lenderNameAr: (json['lender_name_ar'] ?? '').toString(),
      shortTerm: short,
      longTerm: long,
      total: json['total'] == null
          ? short.balance + long.balance
          : custodyParseDouble(json['total']),
      paymentOptions: OwnerLoanOption.parseList(json['payment_options']),
      cashSources: [
        for (final row in _asMapList(json['cash_sources']))
          ExpensePaymentSource.fromJson(row),
      ],
      recent: [
        for (final row in _asMapList(json['recent'])) OwnerLoanEntry.fromJson(row),
      ],
    );
  }
}

/// A page of `get_owner_loan_statement`.
class OwnerLoanStatementPage {
  final List<OwnerLoanEntry> rows;
  final int totalCount;

  const OwnerLoanStatementPage({this.rows = const [], this.totalCount = 0});

  factory OwnerLoanStatementPage.fromJson(Map<String, dynamic> json) {
    final rows = [
      for (final row in _asMapList(json['rows'])) OwnerLoanEntry.fromJson(row),
    ];
    final count = json['total_count'];
    return OwnerLoanStatementPage(
      rows: rows,
      totalCount: count == null ? rows.length : custodyParseDouble(count).toInt(),
    );
  }
}

/// `repay_owner_loan` / `record_owner_deposit` / `move_owner_loan`.
class OwnerLoanMovementResult {
  final String? journalEntry;
  final double shortTermBalance;
  final double longTermBalance;

  const OwnerLoanMovementResult({
    this.journalEntry,
    this.shortTermBalance = 0,
    this.longTermBalance = 0,
  });

  factory OwnerLoanMovementResult.fromJson(Map<String, dynamic> json) {
    return OwnerLoanMovementResult(
      journalEntry: custodyParseNullableString(json['journal_entry']),
      shortTermBalance: custodyParseDouble(json['short_term_balance']),
      longTermBalance: custodyParseDouble(json['long_term_balance']),
    );
  }
}
