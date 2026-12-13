class ShiftBalanceDetail {
  final String modeOfPayment;
  final double openingAmount;
  final double expectedAmount;
  final double closingAmount;
  final double difference;

  const ShiftBalanceDetail({
    required this.modeOfPayment,
    this.openingAmount = 0,
    this.expectedAmount = 0,
    this.closingAmount = 0,
    this.difference = 0,
  });

  factory ShiftBalanceDetail.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic value) {
      if (value is num) return value.toDouble();
      return double.tryParse(value?.toString() ?? '') ?? 0;
    }

    return ShiftBalanceDetail(
      modeOfPayment: (json['mode_of_payment'] ?? '').toString(),
      openingAmount: toDouble(json['opening_amount']),
      expectedAmount: toDouble(json['expected_amount']),
      closingAmount: toDouble(json['closing_amount']),
      difference: toDouble(json['difference']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'mode_of_payment': modeOfPayment,
      'opening_amount': openingAmount,
      'expected_amount': expectedAmount,
      'closing_amount': closingAmount,
      'difference': difference,
    };
  }
}

class ShiftInvoice {
  final String name;
  final String customer;
  final String customerName;
  final double grandTotal;
  final double netTotal;
  final String status;
  final String? postingDate;
  final String? creation;
  final String? deliveryStatus;

  const ShiftInvoice({
    required this.name,
    required this.customer,
    required this.customerName,
    this.grandTotal = 0,
    this.netTotal = 0,
    this.status = '',
    this.postingDate,
    this.creation,
    this.deliveryStatus,
  });

  factory ShiftInvoice.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic value) {
      if (value is num) return value.toDouble();
      return double.tryParse(value?.toString() ?? '') ?? 0;
    }

    return ShiftInvoice(
      name: (json['name'] ?? '').toString(),
      customer: (json['customer'] ?? '').toString(),
      customerName: (json['customer_name'] ?? '').toString(),
      grandTotal: toDouble(json['grand_total']),
      netTotal: toDouble(json['net_total']),
      status: (json['status'] ?? '').toString(),
      postingDate: json['posting_date']?.toString(),
      creation: json['creation']?.toString(),
      deliveryStatus: json['delivery_status']?.toString(),
    );
  }
}

class ShiftAccountMovement {
  final String name;
  final String voucherType;
  final String voucherNo;
  final double debit;
  final double credit;
  final double amount;
  final String? postingDate;
  final String? creation;
  final String? against;
  final String? remarks;

  const ShiftAccountMovement({
    required this.name,
    required this.voucherType,
    required this.voucherNo,
    this.debit = 0,
    this.credit = 0,
    this.amount = 0,
    this.postingDate,
    this.creation,
    this.against,
    this.remarks,
  });

  factory ShiftAccountMovement.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic value) {
      if (value is num) return value.toDouble();
      return double.tryParse(value?.toString() ?? '') ?? 0;
    }

    return ShiftAccountMovement(
      name: (json['name'] ?? '').toString(),
      voucherType: (json['voucher_type'] ?? '').toString(),
      voucherNo: (json['voucher_no'] ?? '').toString(),
      debit: toDouble(json['debit']),
      credit: toDouble(json['credit']),
      amount: toDouble(json['amount']),
      postingDate: json['posting_date']?.toString(),
      creation: json['creation']?.toString(),
      against: json['against']?.toString(),
      remarks: json['remarks']?.toString(),
    );
  }
}

class ShiftEntry {
  final String name;
  final String posProfile;
  final String status;
  final String openedByUser;
  final String openedByName;
  final bool isCurrentUser;
  final DateTime? periodStartDate;
  final List<ShiftBalanceDetail> balanceDetails;

  const ShiftEntry({
    required this.name,
    required this.posProfile,
    required this.status,
    this.openedByUser = '',
    this.openedByName = '',
    this.isCurrentUser = true,
    this.periodStartDate,
    this.balanceDetails = const [],
  });

  factory ShiftEntry.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic value) {
      if (value == null) return null;
      return DateTime.tryParse(value.toString());
    }

    final balancesRaw = json['balance_details'];
    final balances = balancesRaw is List
        ? balancesRaw
            .whereType<Map>()
            .map((e) => ShiftBalanceDetail.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <ShiftBalanceDetail>[];

    return ShiftEntry(
      name: (json['name'] ?? json['opening_entry'] ?? '').toString(),
      posProfile: (json['pos_profile'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      openedByUser: (json['user'] ?? json['owner'] ?? json['created_by'] ?? '').toString(),
      openedByName: (
        json['employee_name'] ??
        json['full_name'] ??
        json['user_fullname'] ??
        json['user_full_name'] ??
        json['opened_by_name'] ??
        ''
      ).toString(),
      isCurrentUser: json['is_current_user'] == 1 || json['is_current_user'] == true,
      periodStartDate: parseDate(json['period_start_date']),
      balanceDetails: balances,
    );
  }
}

/// One courier transaction still unsettled at close: an invoice whose cash is
/// out with a courier, which the closer must confirm line by line.
class ShiftCourierCloseTransaction {
  final String courierTransaction;
  final String referenceInvoice;
  final String customerName;
  final String partyType;
  final String party;
  final String displayName;
  final double amount;
  final double shippingAmount;
  final double netBalance;
  final String dispatchedAt;

  /// True once a previous close already carried this money forward. The second
  /// night is a different conversation from the first, so the UI says so.
  final bool carried;
  final int carryCount;
  final int daysOutstanding;

  const ShiftCourierCloseTransaction({
    required this.courierTransaction,
    this.referenceInvoice = '',
    this.customerName = '',
    this.partyType = '',
    this.party = '',
    this.displayName = '',
    this.amount = 0,
    this.shippingAmount = 0,
    this.netBalance = 0,
    this.dispatchedAt = '',
    this.carried = false,
    this.carryCount = 0,
    this.daysOutstanding = 0,
  });

  String get partyKey => '$partyType::$party';

  factory ShiftCourierCloseTransaction.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic value) {
      if (value is num) return value.toDouble();
      return double.tryParse(value?.toString() ?? '') ?? 0;
    }

    int toInt(dynamic value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    bool toBool(dynamic value) {
      if (value is bool) return value;
      if (value is num) return value != 0;
      final normalized = value?.toString().trim().toLowerCase();
      return normalized == 'true' || normalized == '1' || normalized == 'yes';
    }

    return ShiftCourierCloseTransaction(
      courierTransaction: (json['courier_transaction'] ?? '').toString(),
      referenceInvoice: (json['reference_invoice'] ?? '').toString(),
      customerName: (json['customer_name'] ?? '').toString(),
      partyType: (json['party_type'] ?? '').toString(),
      party: (json['party'] ?? '').toString(),
      displayName: (json['display_name'] ?? '').toString(),
      amount: toDouble(json['amount']),
      shippingAmount: toDouble(json['shipping_amount']),
      netBalance: toDouble(json['net_balance']),
      dispatchedAt: (json['dispatched_at'] ?? '').toString(),
      carried: toBool(json['carried']),
      carryCount: toInt(json['carry_count']),
      daysOutstanding: toInt(json['days_outstanding']),
    );
  }
}

class ShiftCourierCloseParty {
  final String partyType;
  final String party;
  final String displayName;
  final int transactionCount;
  final int invoiceCount;
  final double netBalance;
  final List<String> invoices;

  const ShiftCourierCloseParty({
    required this.partyType,
    required this.party,
    required this.displayName,
    this.transactionCount = 0,
    this.invoiceCount = 0,
    this.netBalance = 0,
    this.invoices = const [],
  });

  factory ShiftCourierCloseParty.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic value) {
      if (value is num) return value.toDouble();
      return double.tryParse(value?.toString() ?? '') ?? 0;
    }

    int toInt(dynamic value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    final invoicesRaw = json['invoices'];
    final invoices = invoicesRaw is List
        ? invoicesRaw.map((invoice) => invoice.toString()).where((invoice) => invoice.isNotEmpty).toList()
        : <String>[];

    return ShiftCourierCloseParty(
      partyType: (json['party_type'] ?? '').toString(),
      party: (json['party'] ?? '').toString(),
      displayName: (json['display_name'] ?? '').toString(),
      transactionCount: toInt(json['transaction_count']),
      invoiceCount: toInt(json['invoice_count']),
      netBalance: toDouble(json['net_balance']),
      invoices: invoices,
    );
  }
}

class ShiftCourierCloseBlock {
  final bool blocked;

  /// The server offers a per-transaction confirmation instead of a hard refusal.
  /// Absent on an older backend, where [blocked] still means "cannot close".
  final bool requiresAcknowledgement;
  final String posProfile;
  final int transactionCount;
  final int invoiceCount;
  final int partyCount;
  final double netBalance;
  final int carriedCount;
  final List<ShiftCourierCloseParty> parties;
  final List<ShiftCourierCloseTransaction> transactions;

  const ShiftCourierCloseBlock({
    required this.blocked,
    required this.posProfile,
    this.requiresAcknowledgement = false,
    this.transactionCount = 0,
    this.invoiceCount = 0,
    this.partyCount = 0,
    this.netBalance = 0,
    this.carriedCount = 0,
    this.parties = const [],
    this.transactions = const [],
  });

  factory ShiftCourierCloseBlock.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic value) {
      if (value is num) return value.toDouble();
      return double.tryParse(value?.toString() ?? '') ?? 0;
    }

    int toInt(dynamic value) {
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? 0;
    }

    bool toBool(dynamic value) {
      if (value is bool) return value;
      if (value is num) return value != 0;
      final normalized = value?.toString().trim().toLowerCase();
      return normalized == 'true' || normalized == '1' || normalized == 'yes';
    }

    final partiesRaw = json['parties'];
    final parties = partiesRaw is List
        ? partiesRaw
            .whereType<Map>()
            .map((party) => ShiftCourierCloseParty.fromJson(Map<String, dynamic>.from(party)))
            .toList()
        : <ShiftCourierCloseParty>[];

    final transactionsRaw = json['transactions'];
    final transactions = transactionsRaw is List
        ? transactionsRaw
            .whereType<Map>()
            .map((row) =>
                ShiftCourierCloseTransaction.fromJson(Map<String, dynamic>.from(row)))
            .where((row) => row.courierTransaction.isNotEmpty)
            .toList()
        : <ShiftCourierCloseTransaction>[];

    return ShiftCourierCloseBlock(
      blocked: toBool(json['blocked']),
      requiresAcknowledgement: toBool(json['requires_acknowledgement']),
      posProfile: (json['pos_profile'] ?? '').toString(),
      transactionCount: toInt(json['transaction_count']),
      invoiceCount: toInt(json['invoice_count']),
      partyCount: toInt(json['party_count']),
      netBalance: toDouble(json['net_balance']),
      carriedCount: toInt(json['carried_count']),
      parties: parties,
      transactions: transactions,
    );
  }
}

/// One open item that keeps a shift from closing.
class ShiftCloseBlockerItem {
  final String ref;
  final String label;
  final String detail;
  final DateTime? since;
  final String? invoice;

  const ShiftCloseBlockerItem({
    required this.ref,
    this.label = '',
    this.detail = '',
    this.since,
    this.invoice,
  });

  factory ShiftCloseBlockerItem.fromJson(Map<String, dynamic> json) {
    final invoice = (json['invoice'] ?? '').toString().trim();
    final sinceRaw = (json['since'] ?? '').toString().trim();
    return ShiftCloseBlockerItem(
      ref: (json['ref'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      detail: (json['detail'] ?? '').toString(),
      since: sinceRaw.isEmpty ? null : DateTime.tryParse(sinceRaw),
      invoice: invoice.isEmpty ? null : invoice,
    );
  }
}

/// One kind of open item (`negative_stock`, `stock_movements`,
/// `drawer_expenses`, `payment_receipts`, `online_payments`).
class ShiftCloseBlockerCategory {
  static const negativeStock = 'negative_stock';
  static const stockMovements = 'stock_movements';
  static const drawerExpenses = 'drawer_expenses';
  static const paymentReceipts = 'payment_receipts';
  static const onlinePayments = 'online_payments';
  static const undeliveredOrders = 'undelivered_orders';

  final String key;
  final int count;
  final List<ShiftCloseBlockerItem> items;

  const ShiftCloseBlockerCategory({
    required this.key,
    this.count = 0,
    this.items = const [],
  });

  bool get isEmpty => count <= 0 && items.isEmpty;

  factory ShiftCloseBlockerCategory.fromJson(Map<String, dynamic> json) {
    final itemsRaw = json['items'];
    final items = itemsRaw is List
        ? itemsRaw
            .whereType<Map>()
            .map((e) => ShiftCloseBlockerItem.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <ShiftCloseBlockerItem>[];
    final count = json['count'];
    return ShiftCloseBlockerCategory(
      key: (json['key'] ?? '').toString(),
      count: count is num
          ? count.toInt()
          : int.tryParse(count?.toString() ?? '') ?? items.length,
      items: items,
    );
  }
}

int _blockerCount(dynamic raw, int fallback) {
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString() ?? '') ?? fallback;
}

String? _blockerText(dynamic raw) {
  final text = (raw ?? '').toString().trim();
  return text.isEmpty ? null : text;
}

List<ShiftCloseBlockerItem> _blockerItems(dynamic raw) => raw is List
    ? raw
        .whereType<Map>()
        .map((e) => ShiftCloseBlockerItem.fromJson(Map<String, dynamic>.from(e)))
        .toList(growable: false)
    : const <ShiftCloseBlockerItem>[];

/// One item a manager allowed the shift to close with. [key] is the category
/// it came from (`payment_receipts`, ...).
class ShiftCloseAllowedItem {
  final String key;
  final ShiftCloseBlockerItem item;

  const ShiftCloseAllowedItem({required this.key, required this.item});

  factory ShiftCloseAllowedItem.fromJson(Map<String, dynamic> json) =>
      ShiftCloseAllowedItem(
        key: (json['key'] ?? '').toString(),
        item: ShiftCloseBlockerItem.fromJson(json),
      );
}

/// `close_blockers.allowed`: a manager allowed this one shift to close with
/// the items open at that moment (`allow_shift_close`). Those items are no
/// longer in `categories`; anything that opened later still blocks.
class ShiftCloseAllowance {
  final int count;
  final List<ShiftCloseAllowedItem> items;
  final String? by;
  final String? byName;
  final DateTime? at;
  final String? reason;

  const ShiftCloseAllowance({
    this.count = 0,
    this.items = const [],
    this.by,
    this.byName,
    this.at,
    this.reason,
  });

  static const empty = ShiftCloseAllowance();

  bool get isEmpty => count <= 0;

  /// Who allowed it, by name when the server sent one.
  String get byLabel => byName ?? by ?? '';

  /// Null-tolerant: anything that is not a map is "no allowance".
  static ShiftCloseAllowance parse(dynamic raw) {
    if (raw is! Map) return empty;
    final json = Map<String, dynamic>.from(raw);
    final itemsRaw = json['items'];
    final items = itemsRaw is List
        ? itemsRaw
            .whereType<Map>()
            .map((e) => ShiftCloseAllowedItem.fromJson(Map<String, dynamic>.from(e)))
            .toList(growable: false)
        : const <ShiftCloseAllowedItem>[];
    final atRaw = _blockerText(json['at']);
    return ShiftCloseAllowance(
      count: _blockerCount(json['count'], items.length),
      items: items,
      by: _blockerText(json['by']),
      byName: _blockerText(json['by_name']),
      at: atRaw == null ? null : DateTime.tryParse(atRaw),
      reason: _blockerText(json['reason']),
    );
  }
}

/// `close_blockers.carried`: online orders still awaiting payment that do not
/// block this close and move to the next shift.
class ShiftCloseCarried {
  final int count;
  final List<ShiftCloseBlockerItem> items;

  const ShiftCloseCarried({this.count = 0, this.items = const []});

  static const empty = ShiftCloseCarried();

  bool get isEmpty => count <= 0;

  /// Null-tolerant: anything that is not a map is "nothing carried".
  static ShiftCloseCarried parse(dynamic raw) {
    if (raw is! Map) return empty;
    final items = _blockerItems(raw['items']);
    return ShiftCloseCarried(
      count: _blockerCount(raw['count'], items.length),
      items: items,
    );
  }
}

/// `close_blockers` from `get_shift_summary` / `get_force_close_preview`.
///
/// A server older than the close gates sends no key at all; [none] stands in
/// for it, so such a server never blocks the End Shift button client-side.
class ShiftCloseBlockers {
  final bool enabled;
  final bool blocked;
  final int total;
  final List<ShiftCloseBlockerCategory> categories;

  /// What a manager allowed this shift to close with, if anything. Those items
  /// are already removed from [categories].
  final ShiftCloseAllowance allowed;

  /// Online orders awaiting payment that move to the next shift.
  final ShiftCloseCarried carried;

  const ShiftCloseBlockers({
    this.enabled = false,
    this.blocked = false,
    this.total = 0,
    this.categories = const [],
    this.allowed = ShiftCloseAllowance.empty,
    this.carried = ShiftCloseCarried.empty,
  });

  static const none = ShiftCloseBlockers();

  /// Categories with something in them, in the server's order.
  List<ShiftCloseBlockerCategory> get openCategories =>
      categories.where((c) => !c.isEmpty).toList(growable: false);

  /// Null-tolerant: anything that is not a map is "no blockers".
  static ShiftCloseBlockers parse(dynamic raw) {
    if (raw is! Map) return none;
    return ShiftCloseBlockers.fromJson(Map<String, dynamic>.from(raw));
  }

  factory ShiftCloseBlockers.fromJson(Map<String, dynamic> json) {
    bool toBool(dynamic value) {
      if (value is bool) return value;
      if (value is num) return value != 0;
      final normalized = value?.toString().trim().toLowerCase();
      return normalized == 'true' || normalized == '1' || normalized == 'yes';
    }

    final categoriesRaw = json['categories'];
    final categories = categoriesRaw is List
        ? categoriesRaw
            .whereType<Map>()
            .map((e) => ShiftCloseBlockerCategory.fromJson(Map<String, dynamic>.from(e)))
            .where((c) => c.key.isNotEmpty)
            .toList()
        : <ShiftCloseBlockerCategory>[];
    final totalRaw = json['total'];
    final total = totalRaw is num
        ? totalRaw.toInt()
        : int.tryParse(totalRaw?.toString() ?? '') ??
            categories.fold<int>(0, (sum, c) => sum + c.count);
    final enabled = json.containsKey('enabled') ? toBool(json['enabled']) : true;
    return ShiftCloseBlockers(
      enabled: enabled,
      blocked: toBool(json['blocked']),
      total: total,
      categories: categories,
      allowed: ShiftCloseAllowance.parse(json['allowed']),
      carried: ShiftCloseCarried.parse(json['carried']),
    );
  }
}

class ShiftSummary {
  final String openingEntry;
  final String status;
  final DateTime? periodStartDate;
  final int invoiceCount;
  final double grandTotal;
  final double netTotal;
  final List<ShiftBalanceDetail> paymentReconciliation;
  final List<ShiftInvoice> salesInvoices;
  final List<ShiftAccountMovement> accountMovements;
  final String? account;
  final double accountBalance;
  final double totalSales;
  final double totalOutflows;
  final double netMovement;
  final String? journalEntry;
  final String? closingEntry;
  final bool amountsHidden;
  final bool varianceVisible;
  final ShiftCourierCloseBlock? courierCloseBlock;

  /// Open items that keep the shift from closing. [ShiftCloseBlockers.none]
  /// when the server predates the close gates.
  final ShiftCloseBlockers closeBlockers;

  /// What this close handed forward, populated on the post-close summary.
  final int carriedCourierCount;
  final double carriedCourierAmount;

  const ShiftSummary({
    required this.openingEntry,
    required this.status,
    this.periodStartDate,
    this.invoiceCount = 0,
    this.grandTotal = 0,
    this.netTotal = 0,
    this.paymentReconciliation = const [],
    this.salesInvoices = const [],
    this.accountMovements = const [],
    this.account,
    this.accountBalance = 0,
    this.totalSales = 0,
    this.totalOutflows = 0,
    this.netMovement = 0,
    this.journalEntry,
    this.closingEntry,
    this.amountsHidden = false,
    this.varianceVisible = false,
    this.courierCloseBlock,
    this.closeBlockers = ShiftCloseBlockers.none,
    this.carriedCourierCount = 0,
    this.carriedCourierAmount = 0,
  });

  factory ShiftSummary.fromJson(Map<String, dynamic> json) {
    double toDouble(dynamic value) {
      if (value is num) return value.toDouble();
      return double.tryParse(value?.toString() ?? '') ?? 0;
    }

    bool toBool(dynamic value) {
      if (value is bool) return value;
      if (value is num) return value != 0;
      final normalized = value?.toString().trim().toLowerCase();
      return normalized == 'true' || normalized == '1' || normalized == 'yes';
    }

    final reconciliationRaw = json['payment_reconciliation'];
    final reconciliation = reconciliationRaw is List
        ? reconciliationRaw
            .whereType<Map>()
            .map((e) => ShiftBalanceDetail.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <ShiftBalanceDetail>[];

    final invoicesRaw = json['sales_invoices'];
    final invoices = invoicesRaw is List
        ? invoicesRaw
            .whereType<Map>()
            .map((e) => ShiftInvoice.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <ShiftInvoice>[];

    final movementsRaw = json['account_movements'];
    final movements = movementsRaw is List
      ? movementsRaw
        .whereType<Map>()
        .map((e) => ShiftAccountMovement.fromJson(Map<String, dynamic>.from(e)))
        .toList()
      : <ShiftAccountMovement>[];
    final courierCloseBlockRaw = json['courier_close_block'];

    return ShiftSummary(
      openingEntry: (json['opening_entry'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      periodStartDate: DateTime.tryParse((json['period_start_date'] ?? '').toString()),
      invoiceCount: (json['invoice_count'] as num?)?.toInt() ?? 0,
      grandTotal: toDouble(json['grand_total']),
      netTotal: toDouble(json['net_total']),
      paymentReconciliation: reconciliation,
      salesInvoices: invoices,
      accountMovements: movements,
      account: json['account']?.toString(),
      accountBalance: toDouble(json['account_balance']),
      totalSales: toDouble(json['total_sales']),
      totalOutflows: toDouble(json['total_outflows']),
      netMovement: toDouble(json['net_movement']),
      journalEntry: json['journal_entry']?.toString(),
      closingEntry: json['closing_entry']?.toString(),
      amountsHidden: toBool(json['amounts_hidden']),
      varianceVisible: toBool(json['variance_visible']),
      courierCloseBlock: courierCloseBlockRaw is Map
          ? ShiftCourierCloseBlock.fromJson(Map<String, dynamic>.from(courierCloseBlockRaw))
          : null,
      closeBlockers: ShiftCloseBlockers.parse(json['close_blockers']),
      carriedCourierCount: (json['carried_courier_count'] as num?)?.toInt() ?? 0,
      carriedCourierAmount: toDouble(json['carried_courier_amount']),
    );
  }
}
