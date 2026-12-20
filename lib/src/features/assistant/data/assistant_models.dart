// Wire models for `jarz_pos.api.assistant.*` (contract 2026-12-03).
//
// Hand-written fromJson/toJson: the drafts are edited on a card and sent back
// verbatim to `confirm`, so every field the server sent is kept and written
// back under the same key, including the ones the card never shows.

/// The draft / answer kinds the backend produces.
abstract final class AssistantKind {
  static const purchaseInvoice = 'purchase_invoice';
  static const expense = 'expense';
  static const production = 'production';
  static const inventoryCount = 'inventory_count';
  static const purchaseRequest = 'purchase_request';
  static const supplierPayment = 'supplier_payment';
  static const stockTransfer = 'stock_transfer';
  static const stockQuestion = 'stock_question';
  static const monthlyPayment = 'monthly_payment';
  static const journeyNote = 'journey_note';
  static const newLead = 'new_lead';
  static const task = 'task';
  static const taskUpdate = 'task_update';
  static const orderNote = 'order_note';
  static const labelOrder = 'label_order';
  static const rosterChange = 'roster_change';
  static const businessQuestion = 'business_question';
  static const ask = 'ask';
  static const approval = 'approval';
  static const undo = 'undo';
  static const delivery = 'delivery';
  static const salesOrder = 'sales_order';
  static const cashTransfer = 'cash_transfer';
  static const unsupported = 'unsupported';

  /// The kinds a user can pick on a chip, in display order. `unsupported` is
  /// only ever an answer.
  static const selectable = <String>[
    purchaseInvoice,
    purchaseRequest,
    supplierPayment,
    expense,
    production,
    inventoryCount,
    stockTransfer,
    stockQuestion,
    monthlyPayment,
    journeyNote,
    newLead,
    task,
    taskUpdate,
    orderNote,
    labelOrder,
    rosterChange,
    businessQuestion,
    ask,
    approval,
    undo,
    delivery,
    salesOrder,
    cashTransfer,
  ];

  /// Kinds that are answered on the spot: no draft, no Confirm.
  static bool isAnswerKind(String kind) =>
      kind == stockQuestion ||
      kind == businessQuestion ||
      kind == ask ||
      kind == unsupported;
}

/// `high` / `medium` / `low`.
abstract final class AssistantConfidence {
  static const high = 'high';
  static const medium = 'medium';
  static const low = 'low';
}

// ── Parsing helpers ───────────────────────────────────────────────────────

String? _str(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

double _num(dynamic value, [double fallback = 0]) {
  if (value == null) return fallback;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().trim()) ?? fallback;
}

double? _numOrNull(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().trim());
}

int? _intOrNull(dynamic value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString().trim());
}

bool _flag(dynamic value) =>
    value == true || value == 1 || value == '1' || value == 'true';

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return <String, dynamic>{};
}

List<Map<String, dynamic>> _mapList(dynamic value) {
  if (value is! List) return const [];
  return [
    for (final row in value)
      if (row is Map) Map<String, dynamic>.from(row),
  ];
}

/// A JSON number that reads as an int when it is whole, so `3` goes back as
/// `3` and not `3.0`.
num _wireNum(double value) =>
    value == value.roundToDouble() && value.abs() < 1e15
    ? value.toInt()
    : value;

/// Local identity for a draft line, so a card can key its text controllers and
/// survive a deletion in the middle of the list. Never sent to the server.
int _lineSeq = 0;
int _nextLineId() => ++_lineSeq;

String _confidence(dynamic value) {
  final text = _str(value)?.toLowerCase();
  switch (text) {
    case AssistantConfidence.high:
    case AssistantConfidence.medium:
    case AssistantConfidence.low:
      return text!;
    default:
      return AssistantConfidence.medium;
  }
}

/// One unit a line may be entered in, with how many stock units it holds.
class AssistantUomOption {
  const AssistantUomOption({required this.uom, required this.factor});

  final String uom;
  final double factor;

  static AssistantUomOption? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final uom = _str(raw['uom']);
    if (uom == null) return null;
    final factor = _numOrNull(raw['factor']);
    return AssistantUomOption(
      uom: uom,
      factor: factor != null && factor > 0 ? factor : 1,
    );
  }

  Map<String, dynamic> toJson() => {'uom': uom, 'factor': _wireNum(factor)};
}

/// The unit facts the server (v5) attaches to a line: its stock unit, how many
/// stock units one of the line's own unit holds, and the units on offer. All
/// optional: an older server sends none and the line then behaves as before.
class AssistantLineUnits {
  const AssistantLineUnits({
    this.stockUom,
    this.conversionFactor,
    this.stockQty,
    this.options = const [],
  });

  final String? stockUom;
  final double? conversionFactor;
  final double? stockQty;
  final List<AssistantUomOption> options;

  static const none = AssistantLineUnits();

  bool get isEmpty =>
      stockUom == null &&
      conversionFactor == null &&
      stockQty == null &&
      options.isEmpty;

  List<String> get optionNames => [for (final o in options) o.uom];

  /// Stock units for [qty] of the line's unit; null while the factor is unknown.
  double? stockQtyFor(double qty) =>
      conversionFactor == null ? null : qty * conversionFactor!;

  /// The same facts after the line's unit changed to [uom]: the factor follows
  /// the matching option (the stock unit is always 1); unknown -> cleared.
  AssistantLineUnits forUom(String? uom) {
    if (uom == null) return this;
    double? factor;
    if (stockUom != null && uom == stockUom) factor = 1;
    for (final o in options) {
      if (o.uom == uom) factor = o.factor;
    }
    return AssistantLineUnits(
      stockUom: stockUom,
      conversionFactor: factor,
      options: options,
    );
  }

  factory AssistantLineUnits.fromJson(Map<String, dynamic> json) {
    final raw = json['uom_options'];
    return AssistantLineUnits(
      stockUom: _str(json['stock_uom']),
      conversionFactor: _numOrNull(json['conversion_factor']),
      stockQty: _numOrNull(json['stock_qty']),
      options: raw is List
          ? [for (final o in raw) ?AssistantUomOption.tryParse(o)]
          : const [],
    );
  }

  /// Adds only what is known, so an old draft round-trips unchanged.
  void addTo(Map<String, dynamic> out, {bool withStockUom = true}) {
    if (withStockUom && stockUom != null) out['stock_uom'] = stockUom;
    if (conversionFactor != null) {
      out['conversion_factor'] = _wireNum(conversionFactor!);
    }
    if (stockQty != null) out['stock_qty'] = _wireNum(stockQty!);
    if (options.isNotEmpty) {
      out['uom_options'] = [for (final o in options) o.toJson()];
    }
  }
}

// ── Bootstrap ─────────────────────────────────────────────────────────────

class AssistantPosProfile {
  const AssistantPosProfile({required this.name, this.warehouse});

  final String name;
  final String? warehouse;

  factory AssistantPosProfile.fromJson(Map<String, dynamic> json) =>
      AssistantPosProfile(
        name: _str(json['name']) ?? '',
        warehouse: _str(json['warehouse']),
      );
}

/// A warehouse the user may send from / to (`bootstrap.transfer`).
class AssistantWarehouseOption {
  const AssistantWarehouseOption({
    required this.warehouse,
    required this.label,
  });

  final String warehouse;
  final String label;

  factory AssistantWarehouseOption.fromJson(Map<String, dynamic> json) {
    final warehouse = _str(json['warehouse']) ?? '';
    return AssistantWarehouseOption(
      warehouse: warehouse,
      label: _str(json['label']) ?? warehouse,
    );
  }
}

/// `bootstrap.transfer`: the same lists the stock-handover screen offers.
class AssistantTransferOptions {
  const AssistantTransferOptions({this.from = const [], this.to = const []});

  final List<AssistantWarehouseOption> from;
  final List<AssistantWarehouseOption> to;

  static const empty = AssistantTransferOptions();

  factory AssistantTransferOptions.fromJson(dynamic json) {
    final map = _asMap(json);
    List<AssistantWarehouseOption> parse(dynamic rows) => _mapList(rows)
        .map(AssistantWarehouseOption.fromJson)
        .where((o) => o.warehouse.isNotEmpty)
        .toList();
    return AssistantTransferOptions(
      from: parse(map['from']),
      to: parse(map['to']),
    );
  }
}

/// One entry of `bootstrap.expense_payment_sources` (G1).
class AssistantPaymentSource {
  const AssistantPaymentSource({
    required this.account,
    required this.label,
    this.category,
  });

  final String account;
  final String label;
  final String? category;

  factory AssistantPaymentSource.fromJson(Map<String, dynamic> json) {
    final account = _str(json['account']) ?? '';
    return AssistantPaymentSource(
      account: account,
      label: _str(json['label']) ?? account,
      category: _str(json['category']),
    );
  }
}

/// One entry of `bootstrap.owner_loan_options`: an "owner paid it" way of
/// paying a purchase or a supplier (`owner_loan:short` / `owner_loan:long`).
/// Only a recorder is sent any; everyone else gets an empty list.
class AssistantOwnerLoanOption {
  const AssistantOwnerLoanOption({
    required this.value,
    this.term,
    this.labelEn,
    this.labelAr,
    this.balance,
  });

  /// The `payment_option` the draft carries.
  final String value;

  /// `short` / `long`.
  final String? term;
  final String? labelEn;
  final String? labelAr;
  final double? balance;

  factory AssistantOwnerLoanOption.fromJson(Map<String, dynamic> json) {
    return AssistantOwnerLoanOption(
      value: _str(json['value'])?.toLowerCase() ?? '',
      term: _str(json['term'])?.toLowerCase(),
      labelEn: _str(json['label_en']),
      labelAr: _str(json['label_ar']),
      balance: _numOrNull(json['balance']),
    );
  }
}

/// One entry of `bootstrap.cash_accounts` (V4): an account cash may be moved
/// from / to, with what it holds now.
class AssistantCashAccount {
  const AssistantCashAccount({
    required this.account,
    required this.label,
    this.balance,
  });

  final String account;
  final String label;
  final double? balance;

  factory AssistantCashAccount.fromJson(Map<String, dynamic> json) {
    final account = _str(json['account']) ?? '';
    return AssistantCashAccount(
      account: account,
      label: _str(json['label']) ?? account,
      balance: _numOrNull(json['balance']),
    );
  }
}

/// A plain value + label option (a shift type, a day-off type).
class AssistantOption {
  const AssistantOption({required this.value, required this.label});

  final String value;
  final String label;

  /// A bare string, or a map carrying the value under one of the usual keys.
  static AssistantOption? parse(dynamic raw) {
    if (raw is Map) {
      final map = Map<String, dynamic>.from(raw);
      final value = _str(
        map['value'] ?? map['name'] ?? map['shift_type'] ?? map['id'],
      );
      if (value == null) return null;
      return AssistantOption(
        value: value,
        label: _str(map['label'] ?? map['shift_name']) ?? value,
      );
    }
    final value = _str(raw);
    return value == null ? null : AssistantOption(value: value, label: value);
  }
}

/// `bootstrap.roster`: what a roster change may pick from.
class AssistantRosterOptions {
  const AssistantRosterOptions({
    this.shiftTypes = const [],
    this.offTypes = const [],
  });

  final List<AssistantOption> shiftTypes;
  final List<AssistantOption> offTypes;

  static const empty = AssistantRosterOptions();

  factory AssistantRosterOptions.fromJson(dynamic json) {
    final map = _asMap(json);
    List<AssistantOption> parse(dynamic rows) => rows is List
        ? [for (final row in rows) ?AssistantOption.parse(row)]
        : const [];
    return AssistantRosterOptions(
      shiftTypes: parse(map['shift_types']),
      offTypes: parse(map['off_types']),
    );
  }
}

class AssistantBootstrap {
  const AssistantBootstrap({
    required this.kinds,
    required this.posProfiles,
    this.today,
    this.maxAudioSeconds = 120,
    this.transfer = AssistantTransferOptions.empty,
    this.expensePaymentSources = const [],
    this.monthlyPaymentSources = const [],
    this.roster = AssistantRosterOptions.empty,
    this.businessTopics = const [],
    this.approvalQueues = const [],
    this.salesOrderProfiles = const [],
    this.cashAccounts = const [],
    this.countWarehouses = const [],
    this.ownerLoanOptions = const [],
  });

  /// "Paid by the owner" payment options for purchases and supplier payments
  /// (`owner_loan_options`); empty unless this user may record owner loans.
  final List<AssistantOwnerLoanOption> ownerLoanOptions;

  /// Warehouses the user may count (v5); empty = branches only.
  final List<AssistantWarehouseOption> countWarehouses;

  /// Accounts cash may be moved between (V4); only sent to managers.
  final List<AssistantCashAccount> cashAccounts;

  /// The POS profiles a phone order may be rung up on (Version 3).
  final List<String> salesOrderProfiles;

  /// The approval queues this user may act on (Version 3).
  final List<String> approvalQueues;

  /// `sales` / `cash` / `supplier_owed`: what this user may ask about.
  final List<String> businessTopics;

  /// Accounts a rent / salary payment may come from (Release 2).
  final List<AssistantPaymentSource> monthlyPaymentSources;
  final AssistantRosterOptions roster;

  /// Both optional: an older server does not send them.
  final AssistantTransferOptions transfer;
  final List<AssistantPaymentSource> expensePaymentSources;

  /// kind -> allowed. Only `true` entries are offered.
  final Map<String, bool> kinds;
  final List<AssistantPosProfile> posProfiles;
  final String? today;
  final int maxAudioSeconds;

  /// The selectable kinds this user may ask for, in chip order.
  List<String> get allowedKinds => [
    for (final kind in AssistantKind.selectable)
      if (kinds[kind] == true) kind,
    // A kind a newer server offers that this app has no name for yet: it
    // lands in the sheet's "Other" group under its raw name.
    for (final entry in kinds.entries)
      if (entry.value &&
          entry.key != AssistantKind.unsupported &&
          !AssistantKind.selectable.contains(entry.key))
        entry.key,
  ];

  bool get hasAnyKind => allowedKinds.isNotEmpty;

  factory AssistantBootstrap.fromJson(Map<String, dynamic> json) {
    final kindsJson = _asMap(json['kinds']);
    final seconds = _intOrNull(json['max_audio_seconds']);
    return AssistantBootstrap(
      kinds: {
        for (final entry in kindsJson.entries) entry.key: _flag(entry.value),
      },
      posProfiles: _mapList(json['pos_profiles'])
          .map(AssistantPosProfile.fromJson)
          .where((p) => p.name.isNotEmpty)
          .toList(),
      today: _str(json['today']),
      maxAudioSeconds: seconds != null && seconds > 0 ? seconds : 120,
      transfer: AssistantTransferOptions.fromJson(json['transfer']),
      expensePaymentSources: _mapList(json['expense_payment_sources'])
          .map(AssistantPaymentSource.fromJson)
          .where((s) => s.account.isNotEmpty)
          .toList(),
      monthlyPaymentSources: _mapList(json['monthly_payment_sources'])
          .map(AssistantPaymentSource.fromJson)
          .where((s) => s.account.isNotEmpty)
          .toList(),
      roster: AssistantRosterOptions.fromJson(json['roster']),
      ownerLoanOptions: _mapList(json['owner_loan_options'])
          .map(AssistantOwnerLoanOption.fromJson)
          .where((o) => PurchaseDraft.isOwnerLoanOption(o.value))
          .toList(),
      countWarehouses: _mapList(json['count_warehouses'])
          .map(AssistantWarehouseOption.fromJson)
          .where((o) => o.warehouse.isNotEmpty)
          .toList(),
      cashAccounts: _mapList(json['cash_accounts'])
          .map(AssistantCashAccount.fromJson)
          .where((a) => a.account.isNotEmpty)
          .toList(),
      businessTopics: json['business_topics'] is List
          ? [
              for (final t in json['business_topics'] as List)
                if (_str(t) != null) _str(t)!,
            ]
          : const [],
      salesOrderProfiles: json['sales_order_profiles'] is List
          ? [
              for (final p in json['sales_order_profiles'] as List)
                if (_str(p) != null) _str(p)!,
            ]
          : const [],
      approvalQueues: json['approval_queues'] is List
          ? [
              for (final q in json['approval_queues'] as List)
                if (_str(q) != null) _str(q)!,
            ]
          : const [],
    );
  }
}

// ── Drafts ────────────────────────────────────────────────────────────────

/// One of the editable drafts. [toJson] is exactly what `confirm` takes.
sealed class AssistantDraft {
  const AssistantDraft();

  String get kind;

  Map<String, dynamic> toJson();

  /// Whether every field `confirm` needs is filled. The card keeps Confirm
  /// disabled until it is.
  bool get isComplete;

  /// Parses [json] for [kind]; null for kinds that carry no draft.
  static AssistantDraft? fromJson(String kind, dynamic json) {
    if (json is! Map) return null;
    final map = Map<String, dynamic>.from(json);
    switch (kind) {
      case AssistantKind.purchaseInvoice:
        return PurchaseDraft.fromJson(map);
      case AssistantKind.expense:
        return ExpenseDraft.fromJson(map);
      case AssistantKind.production:
        return ProductionDraft.fromJson(map);
      case AssistantKind.inventoryCount:
        return InventoryCountDraft.fromJson(map);
      case AssistantKind.purchaseRequest:
        return PurchaseRequestDraft.fromJson(map);
      case AssistantKind.supplierPayment:
        return SupplierPaymentDraft.fromJson(map);
      case AssistantKind.stockTransfer:
        return StockTransferDraft.fromJson(map);
      case AssistantKind.monthlyPayment:
        return MonthlyPaymentDraft.fromJson(map);
      case AssistantKind.journeyNote:
        return JourneyNoteDraft.fromJson(map);
      case AssistantKind.newLead:
        return NewLeadDraft.fromJson(map);
      case AssistantKind.task:
        return TaskDraft.fromJson(map);
      case AssistantKind.taskUpdate:
        return TaskUpdateDraft.fromJson(map);
      case AssistantKind.orderNote:
        return OrderNoteDraft.fromJson(map);
      case AssistantKind.labelOrder:
        return LabelOrderDraft.fromJson(map);
      case AssistantKind.rosterChange:
        return RosterChangeDraft.fromJson(map);
      case AssistantKind.approval:
        return ApprovalDraft.fromJson(map);
      case AssistantKind.undo:
        return UndoDraft.fromJson(map);
      case AssistantKind.delivery:
        return DeliveryDraft.fromJson(map);
      case AssistantKind.salesOrder:
        return SalesOrderDraft.fromJson(map);
      case AssistantKind.cashTransfer:
        return CashTransferDraft.fromJson(map);
      default:
        return null;
    }
  }
}

// Purchase invoice ----------------------------------------------------------

class PurchaseDraftLine {
  PurchaseDraftLine({
    int? id,
    this.sourceText,
    this.itemCode,
    this.itemName,
    this.qty = 0,
    this.uom,
    this.rate = 0,
    this.units = AssistantLineUnits.none,
    this.confidence = AssistantConfidence.medium,
    this.vat = '',
    this.perUnitQty = 0,
    this.perUnitUom,
    this.enteredQty,
    this.enteredUom,
    this.priceFar = false,
    this.priceRatio,
    this.priceChecked = false,
  }) : id = id ?? _nextLineId();

  final int id;
  final String? sourceText;
  final String? itemCode;
  final String? itemName;
  final double qty;
  final String? uom;
  final double rate;
  final AssistantLineUnits units;
  final String confidence;

  /// `''` (follow the header), `none` (0%) or `yes` (taxed).
  final String vat;

  /// How much ONE of the spoken unit holds (0 = not said), and its unit.
  final double perUnitQty;
  final String? perUnitUom;

  /// What was said before the server converted it ("2 carton").
  final double? enteredQty;
  final String? enteredUom;

  /// Server: the price per stock unit is >= 10x away from the last price.
  final bool priceFar;
  final double? priceRatio;

  /// The user ticked "The price is right".
  final bool priceChecked;

  double get amount => qty * rate;
  bool get isLowConfidence => confidence == AssistantConfidence.low;
  bool get isMatched => itemCode != null && itemCode!.isNotEmpty;
  bool get isComplete =>
      isMatched && qty > 0 && rate >= 0 && (!priceFar || priceChecked);

  /// "2 carton = 5.76 Kg" is only true while the user has not edited the line.
  bool get hasEnteredNote =>
      enteredQty != null && (enteredUom?.isNotEmpty ?? false) && perUnitQty > 0;

  PurchaseDraftLine copyWith({
    String? itemCode,
    String? itemName,
    double? qty,
    String? uom,
    double? rate,
    String? confidence,
    String? vat,
    bool? priceChecked,
    bool clearEntered = false,
  }) => PurchaseDraftLine(
    id: id,
    sourceText: sourceText,
    itemCode: itemCode ?? this.itemCode,
    itemName: itemName ?? this.itemName,
    qty: qty ?? this.qty,
    uom: uom ?? this.uom,
    rate: rate ?? this.rate,
    units: uom == null
        ? (itemCode != null && itemCode != this.itemCode
              ? AssistantLineUnits.none
              : units)
        : units.forUom(uom),
    confidence: confidence ?? this.confidence,
    vat: vat ?? this.vat,
    perUnitQty: perUnitQty,
    perUnitUom: perUnitUom,
    enteredQty: clearEntered ? null : enteredQty,
    enteredUom: clearEntered ? null : enteredUom,
    priceFar: priceFar,
    priceRatio: priceRatio,
    priceChecked: priceChecked ?? this.priceChecked,
  );

  factory PurchaseDraftLine.fromJson(Map<String, dynamic> json) =>
      PurchaseDraftLine(
        sourceText: _str(json['source_text']),
        itemCode: _str(json['item_code']),
        itemName: _str(json['item_name']),
        qty: _num(json['qty']),
        uom: _str(json['uom']),
        rate: _num(json['rate']),
        units: AssistantLineUnits.fromJson(json),
        confidence: _confidence(json['confidence']),
        vat: _lineVat(json['vat']),
        perUnitQty: _num(json['per_unit_qty']),
        perUnitUom: _str(json['per_unit_uom']),
        enteredQty: _numOrNull(json['entered_qty']),
        enteredUom: _str(json['entered_uom']),
        priceFar: _flag(json['price_far']),
        priceRatio: _numOrNull(json['price_ratio']),
        priceChecked: _flag(json['price_checked']),
      );

  static String _lineVat(Object? raw) {
    final v = _str(raw)?.toLowerCase();
    return v == PurchaseDraft.vatNone || v == PurchaseDraft.vatYes ? v! : '';
  }

  Map<String, dynamic> toJson() {
    final out = <String, dynamic>{
      'source_text': sourceText,
      'item_code': itemCode,
      'item_name': itemName,
      'qty': _wireNum(qty),
      'uom': uom,
      'rate': _wireNum(rate),
      'amount': _wireNum(amount),
      'confidence': confidence,
      if (vat.isNotEmpty) 'vat': vat,
      if (perUnitQty > 0) 'per_unit_qty': _wireNum(perUnitQty),
      if (perUnitUom != null) 'per_unit_uom': perUnitUom,
      if (enteredQty != null) 'entered_qty': _wireNum(enteredQty!),
      if (enteredUom != null) 'entered_uom': enteredUom,
      if (priceFar) 'price_far': true,
      if (priceRatio != null) 'price_ratio': priceRatio,
      if (priceChecked) 'price_checked': true,
    };
    units.addTo(out);
    return out;
  }
}

class PurchaseDraft extends AssistantDraft {
  const PurchaseDraft({
    this.supplier,
    this.supplierName,
    this.supplierText,
    this.billNo,
    this.billDate,
    this.postingDate,
    this.isPaid = false,
    this.paymentOption,
    this.remarks,
    this.totalOnDocument,
    this.discountOnDocument,
    this.vat = '',
    this.lines = const [],
    this.supplierNew = false,
    this.supplierFromAlias = false,
    this.possibleDuplicate,
    this.allowDuplicate = false,
  });

  final String? supplier;
  final String? supplierName;
  final String? supplierText;

  /// Create a new Supplier named [supplierText] at confirm (supplier empty).
  final bool supplierNew;

  /// Server: the supplier was filled from a learned name (display only).
  final bool supplierFromAlias;

  /// Server: a submitted invoice that looks like this bill.
  final PurchaseDuplicate? possibleDuplicate;

  /// The user ticked "Not a duplicate, add anyway".
  final bool allowDuplicate;
  final String? billNo;
  final String? billDate;
  final String? postingDate;
  final bool isPaid;

  /// `cash` / `instapay` / `owner_loan:short` / `owner_loan:long`; only
  /// meaningful when [isPaid].
  final String? paymentOption;
  final String? remarks;

  /// The final net payable printed on the bill.
  final double? totalOnDocument;

  /// The invoice-level discount printed on the bill, if any.
  final double? discountOnDocument;

  /// `none` (the bill charges no VAT), `yes`, or `''` (not stated — the
  /// server applies its default VAT).
  final String vat;
  final List<PurchaseDraftLine> lines;

  static const paymentCash = 'cash';
  static const paymentInstapay = 'instapay';
  static const paymentOwnerLoanShort = 'owner_loan:short';
  static const paymentOwnerLoanLong = 'owner_loan:long';

  /// `owner_loan:short` / `owner_loan:long`: paid from the owner's pocket.
  static bool isOwnerLoanOption(String? option) =>
      option == paymentOwnerLoanShort || option == paymentOwnerLoanLong;

  /// Every payment option a purchase or supplier-payment draft may carry.
  static bool isKnownPaymentOption(String? option) =>
      option == paymentCash ||
      option == paymentInstapay ||
      isOwnerLoanOption(option);
  static const vatNone = 'none';
  static const vatYes = 'yes';

  @override
  String get kind => AssistantKind.purchaseInvoice;

  /// The sum of the line amounts, before the invoice-level discount.
  double get linesTotal =>
      lines.fold<double>(0, (sum, line) => sum + line.amount);

  /// The invoice-level discount, or 0 when none is printed.
  double get discount =>
      (discountOnDocument ?? 0) > 0 ? discountOnDocument! : 0;

  /// The lines total net of the invoice-level discount.
  double get computedTotal => linesTotal - discount;

  /// The printed total differs from the discounted lines total by more than
  /// half a pound.
  bool get totalMismatch =>
      totalOnDocument != null && (totalOnDocument! - computedTotal).abs() > 0.5;

  @override
  bool get isComplete =>
      ((supplier?.isNotEmpty ?? false) ||
          (supplierNew && (supplierText?.trim().isNotEmpty ?? false))) &&
      (possibleDuplicate == null || allowDuplicate) &&
      lines.isNotEmpty &&
      lines.every((l) => l.isComplete) &&
      (!isPaid || paymentOption != null);

  PurchaseDraft copyWith({
    String? supplier,
    String? supplierName,
    String? billNo,
    String? billDate,
    String? postingDate,
    bool? isPaid,
    String? paymentOption,
    bool clearPaymentOption = false,
    String? remarks,
    double? discountOnDocument,
    bool clearDiscountOnDocument = false,
    String? vat,
    List<PurchaseDraftLine>? lines,
    String? supplierText,
    bool? supplierNew,
    bool clearSupplier = false,
    bool? allowDuplicate,
  }) => PurchaseDraft(
    supplier: clearSupplier ? null : (supplier ?? this.supplier),
    supplierName: clearSupplier ? null : (supplierName ?? this.supplierName),
    supplierText: supplierText ?? this.supplierText,
    supplierNew: supplierNew ?? this.supplierNew,
    supplierFromAlias: clearSupplier || supplier != null
        ? false
        : supplierFromAlias,
    possibleDuplicate: possibleDuplicate,
    allowDuplicate: allowDuplicate ?? this.allowDuplicate,
    billNo: billNo ?? this.billNo,
    billDate: billDate ?? this.billDate,
    postingDate: postingDate ?? this.postingDate,
    isPaid: isPaid ?? this.isPaid,
    paymentOption: clearPaymentOption
        ? null
        : (paymentOption ?? this.paymentOption),
    remarks: remarks ?? this.remarks,
    totalOnDocument: totalOnDocument,
    discountOnDocument: clearDiscountOnDocument
        ? null
        : (discountOnDocument ?? this.discountOnDocument),
    vat: vat ?? this.vat,
    lines: lines ?? this.lines,
  );

  factory PurchaseDraft.fromJson(Map<String, dynamic> json) {
    final option = _str(json['payment_option'])?.toLowerCase();
    final vat = _str(json['vat'])?.toLowerCase();
    return PurchaseDraft(
      supplier: _str(json['supplier']),
      supplierName: _str(json['supplier_name']),
      supplierText: _str(json['supplier_text']),
      billNo: _str(json['bill_no']),
      billDate: _str(json['bill_date']),
      postingDate: _str(json['posting_date']),
      isPaid: _flag(json['is_paid']),
      paymentOption: isKnownPaymentOption(option) ? option : null,
      remarks: _str(json['remarks']),
      totalOnDocument: _numOrNull(json['total_on_document']),
      discountOnDocument: _numOrNull(json['discount_on_document']),
      vat: vat == vatNone || vat == vatYes ? vat! : '',
      lines: _mapList(json['lines']).map(PurchaseDraftLine.fromJson).toList(),
      supplierNew: _flag(json['supplier_new']),
      supplierFromAlias: _flag(json['supplier_from_alias']),
      possibleDuplicate: json['possible_duplicate'] is Map
          ? PurchaseDuplicate.fromJson(
              Map<String, dynamic>.from(json['possible_duplicate'] as Map),
            )
          : null,
      allowDuplicate: _flag(json['allow_duplicate']),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'supplier': supplier,
    'supplier_name': supplierName,
    'supplier_text': supplierText,
    'bill_no': billNo,
    'bill_date': billDate,
    'posting_date': postingDate,
    'is_paid': isPaid ? 1 : 0,
    'payment_option': isPaid ? paymentOption : null,
    'remarks': remarks,
    'total_on_document': totalOnDocument == null
        ? null
        : _wireNum(totalOnDocument!),
    'discount_on_document': discountOnDocument == null
        ? null
        : _wireNum(discountOnDocument!),
    'vat': vat,
    'lines': [for (final line in lines) line.toJson()],
    if (supplierNew) 'supplier_new': true,
    if (supplierFromAlias) 'supplier_from_alias': true,
    if (possibleDuplicate != null)
      'possible_duplicate': possibleDuplicate!.toJson(),
    if (allowDuplicate) 'allow_duplicate': true,
  };
}

/// A submitted Purchase Invoice that looks like the bill being entered.
class PurchaseDuplicate {
  const PurchaseDuplicate({
    required this.name,
    this.postingDate,
    this.grandTotal,
    this.billNo,
  });

  final String name;
  final String? postingDate;
  final double? grandTotal;
  final String? billNo;

  factory PurchaseDuplicate.fromJson(Map<String, dynamic> json) =>
      PurchaseDuplicate(
        name: _str(json['name']) ?? '',
        postingDate: _str(json['posting_date']),
        grandTotal: _numOrNull(json['grand_total']),
        billNo: _str(json['bill_no']),
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'posting_date': postingDate,
    'grand_total': grandTotal == null ? null : _wireNum(grandTotal!),
    'bill_no': billNo,
  };
}

// Expense -------------------------------------------------------------------

class ExpenseDraft extends AssistantDraft {
  const ExpenseDraft({
    this.amount = 0,
    this.reasonAccount,
    this.reasonLabel,
    this.expenseDate,
    this.remarks,
    this.posProfile,
    this.payingAccount,
    this.periodFrom,
    this.periodTo,
  });

  final double amount;
  final String? reasonAccount;
  final String? reasonLabel;
  final String? expenseDate;
  final String? remarks;

  /// Staff: the branch (one of theirs) the cash comes out of.
  final String? posProfile;

  /// Manager: the account it is paid from.
  final String? payingAccount;
  final String? periodFrom;
  final String? periodTo;

  @override
  String get kind => AssistantKind.expense;

  @override
  bool get isComplete =>
      amount > 0 &&
      (reasonAccount?.isNotEmpty ?? false) &&
      ((posProfile?.isNotEmpty ?? false) ||
          (payingAccount?.isNotEmpty ?? false));

  ExpenseDraft copyWith({
    double? amount,
    String? reasonAccount,
    String? reasonLabel,
    String? expenseDate,
    String? remarks,
    String? posProfile,
    bool clearPosProfile = false,
    String? payingAccount,
    bool clearPayingAccount = false,
  }) => ExpenseDraft(
    amount: amount ?? this.amount,
    reasonAccount: reasonAccount ?? this.reasonAccount,
    reasonLabel: reasonLabel ?? this.reasonLabel,
    expenseDate: expenseDate ?? this.expenseDate,
    remarks: remarks ?? this.remarks,
    posProfile: clearPosProfile ? null : (posProfile ?? this.posProfile),
    payingAccount: clearPayingAccount
        ? null
        : (payingAccount ?? this.payingAccount),
    periodFrom: periodFrom,
    periodTo: periodTo,
  );

  factory ExpenseDraft.fromJson(Map<String, dynamic> json) => ExpenseDraft(
    amount: _num(json['amount']),
    reasonAccount: _str(json['reason_account']),
    reasonLabel: _str(json['reason_label']),
    expenseDate: _str(json['expense_date']),
    remarks: _str(json['remarks']),
    posProfile: _str(json['pos_profile']),
    payingAccount: _str(json['paying_account']),
    periodFrom: _str(json['period_from']),
    periodTo: _str(json['period_to']),
  );

  @override
  Map<String, dynamic> toJson() => {
    'amount': _wireNum(amount),
    'reason_account': reasonAccount,
    'reason_label': reasonLabel,
    'expense_date': expenseDate,
    'remarks': remarks,
    'pos_profile': posProfile,
    'paying_account': payingAccount,
    'period_from': periodFrom,
    'period_to': periodTo,
  };
}

// Production shortage fix (v6) ---------------------------------------------

abstract final class AssistantShortageMethod {
  static const make = 'make';
  static const count = 'count';
}

/// One short item of a production basket: what is missing and how the server
/// proposes to cover it. The card never edits the quantities.
class AssistantShortageItem {
  const AssistantShortageItem({
    required this.itemCode,
    this.itemName,
    this.uom,
    this.warehouse,
    this.required,
    this.available,
    this.missing = 0,
    this.method = AssistantShortageMethod.count,
    this.allowed = const [],
    this.bomName,
    this.batchQty,
    this.blocked,
    this.blockedMake = false,
    this.raw = const [],
  });

  final String itemCode;
  final String? itemName;
  final String? uom;
  final String? warehouse;
  final double? required;
  final double? available;
  final double missing;

  /// The server's recommended method.
  final String method;
  final List<String> allowed;
  final String? bomName;
  final double? batchQty;

  /// Why this row cannot be fixed by this user (`needs a manager`), or null.
  final String? blocked;

  /// The user may not make this item (Make is disabled).
  final bool blockedMake;

  /// What the base's own manufacture is short of (each counted).
  final List<AssistantShortageItem> raw;

  bool get isBlocked => blocked != null && blocked!.isNotEmpty;
  bool get canMake => allowed.contains(AssistantShortageMethod.make);

  /// "About N batches" of a base: missing over the recipe's batch size.
  double? get batches =>
      batchQty != null && batchQty! > 0 ? missing / batchQty! : null;

  factory AssistantShortageItem.fromJson(Map<String, dynamic> json) {
    final allowed = json['allowed'];
    final method = _str(json['method']);
    return AssistantShortageItem(
      itemCode: _str(json['item_code']) ?? '',
      itemName: _str(json['item_name']),
      uom: _str(json['uom']),
      warehouse: _str(json['warehouse']),
      required: _numOrNull(json['required']),
      available: _numOrNull(json['available']),
      missing: _num(json['missing']),
      method: method == AssistantShortageMethod.make
          ? AssistantShortageMethod.make
          : AssistantShortageMethod.count,
      allowed: allowed is List
          ? [
              for (final a in allowed)
                if (_str(a) != null) _str(a)!,
            ]
          : [if (method != null) method],
      bomName: _str(json['bom_name']),
      batchQty: _numOrNull(json['batch_qty']),
      blocked: _str(json['blocked']),
      blockedMake: _flag(json['blocked_make']),
      raw: [
        for (final r in _mapList(json['raw']))
          AssistantShortageItem.fromJson(r),
      ].where((r) => r.itemCode.isNotEmpty).toList(),
    );
  }
}

/// `draft.shortage_fix` / the failed request's `shortage_fix`. Only [enabled]
/// and [choices] go back to the server.
class AssistantShortageFix {
  const AssistantShortageFix({
    this.enabled = false,
    this.items = const [],
    this.choices = const {},
    this.productionAt,
    this.baseAt,
    this.canMake = true,
    this.canCount = true,
  });

  final bool enabled;
  final List<AssistantShortageItem> items;

  /// When the jars are recorded, and when the bases would be made (-10 min).
  final String? productionAt;
  final String? baseAt;
  final bool canMake;
  final bool canCount;

  /// item_code -> method the user picked (absent = the server's pick).
  final Map<String, String> choices;

  bool get hasItems => items.isNotEmpty;

  /// The method in force for [item]: the user's pick if still allowed.
  String methodFor(AssistantShortageItem item) {
    final picked = choices[item.itemCode];
    if (picked != null &&
        (item.allowed.isEmpty || item.allowed.contains(picked))) {
      return picked;
    }
    // The user cannot make it: start from Count when that is on offer.
    if (item.blockedMake &&
        item.method == AssistantShortageMethod.make &&
        item.allowed.contains(AssistantShortageMethod.count)) {
      return AssistantShortageMethod.count;
    }
    return item.method;
  }

  AssistantShortageFix copyWith({
    bool? enabled,
    Map<String, String>? choices,
  }) => AssistantShortageFix(
    enabled: enabled ?? this.enabled,
    items: items,
    choices: choices ?? this.choices,
    productionAt: productionAt,
    baseAt: baseAt,
    canMake: canMake,
    canCount: canCount,
  );

  AssistantShortageFix withChoice(String itemCode, String method) =>
      copyWith(choices: {...choices, itemCode: method});

  static AssistantShortageFix? tryParse(dynamic raw) {
    if (raw is! Map) return null;
    final json = Map<String, dynamic>.from(raw);
    final choices = json['choices'];
    return AssistantShortageFix(
      enabled: _flag(json['enabled']),
      items: [
        for (final i in _mapList(json['items']))
          AssistantShortageItem.fromJson(i),
      ].where((i) => i.itemCode.isNotEmpty).toList(),
      productionAt: _str(json['production_at']),
      baseAt: _str(json['base_at']),
      canMake: json['can_make'] == null ? true : _flag(json['can_make']),
      canCount: json['can_count'] == null ? true : _flag(json['can_count']),
      choices: choices is Map
          ? {
              for (final e in choices.entries)
                if (_str(e.value) != null) e.key.toString(): _str(e.value)!,
            }
          : const {},
    );
  }

  /// Exactly what confirm takes: the switch and the choices, never quantities.
  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'choices': {for (final i in items) i.itemCode: methodFor(i)},
  };
}

// Production ----------------------------------------------------------------

class ProductionDraftLine {
  ProductionDraftLine({
    int? id,
    this.sourceText,
    this.itemCode,
    this.itemName,
    this.qty = 0,
    this.bomName,
    this.stockUom,
    this.batches,
    this.batchQty,
    this.batchUom,
    this.confidence = AssistantConfidence.medium,
  }) : id = id ?? _nextLineId();

  final int id;
  final String? sourceText;
  final String? itemCode;
  final String? itemName;
  final double qty;
  final String? bomName;
  final String? stockUom;

  /// v5: the batch count while [qty] is still derived from it (null once the
  /// quantity was typed by hand or the item has no batch size).
  final double? batches;

  /// What one batch of the recipe makes, in [batchUom] (the stock unit).
  final double? batchQty;
  final String? batchUom;
  final String confidence;

  bool get hasBatchSize => batchQty != null && batchQty! > 0;

  /// The batch count shown: the linked one, else [qty] over the batch size.
  double? get batchesShown {
    if (!hasBatchSize) return null;
    return batches ?? qty / batchQty!;
  }

  /// True while the batch count is only an estimate from a typed quantity.
  bool get batchesApprox => hasBatchSize && batches == null;

  bool get isLowConfidence => confidence == AssistantConfidence.low;
  bool get isMatched => itemCode != null && itemCode!.isNotEmpty;
  bool get isComplete => isMatched && qty > 0;

  /// A picked item replaces the server's BOM (it belonged to the old item) with
  /// the one the item search returned; the server resolves the active default
  /// BOM again on confirm when there is none.
  ProductionDraftLine withItem(
    String code,
    String? name, {
    String? stockUom,
    String? bomName,
  }) => ProductionDraftLine(
    id: id,
    sourceText: sourceText,
    itemCode: code,
    itemName: name,
    qty: qty,
    bomName: bomName ?? (code == itemCode ? this.bomName : null),
    stockUom: stockUom ?? (code == itemCode ? this.stockUom : null),
    // A different item has a different recipe: its batch size is unknown.
    batches: code == itemCode ? batches : null,
    batchQty: code == itemCode ? batchQty : null,
    batchUom: code == itemCode ? batchUom : null,
    confidence: AssistantConfidence.high,
  );

  /// Typing a quantity breaks the link to the batch count (it becomes an
  /// estimate); the batch size stays for the "about N batches" hint.
  ProductionDraftLine copyWith({double? qty}) => ProductionDraftLine(
    id: id,
    sourceText: sourceText,
    itemCode: itemCode,
    itemName: itemName,
    qty: qty ?? this.qty,
    bomName: bomName,
    stockUom: stockUom,
    batches: qty == null ? batches : null,
    batchQty: batchQty,
    batchUom: batchUom,
    confidence: confidence,
  );

  /// Typing a batch count sets the quantity to batches x batch size.
  ProductionDraftLine withBatches(double value) => ProductionDraftLine(
    id: id,
    sourceText: sourceText,
    itemCode: itemCode,
    itemName: itemName,
    qty: hasBatchSize ? (value * batchQty! * 1000).round() / 1000 : qty,
    bomName: bomName,
    stockUom: stockUom,
    batches: value,
    batchQty: batchQty,
    batchUom: batchUom,
    confidence: confidence,
  );

  factory ProductionDraftLine.fromJson(Map<String, dynamic> json) =>
      ProductionDraftLine(
        sourceText: _str(json['source_text']),
        itemCode: _str(json['item_code']),
        itemName: _str(json['item_name']),
        qty: _num(json['qty']),
        bomName: _str(json['bom_name']),
        stockUom: _str(json['stock_uom']),
        batches: _numOrNull(json['batches']),
        batchQty: _numOrNull(json['batch_qty']),
        batchUom: _str(json['batch_uom']),
        confidence: _confidence(json['confidence']),
      );

  Map<String, dynamic> toJson() => {
    'source_text': sourceText,
    'item_code': itemCode,
    'item_name': itemName,
    'qty': _wireNum(qty),
    'bom_name': bomName,
    'stock_uom': stockUom,
    if (batches != null) 'batches': _wireNum(batches!),
    if (batchQty != null) 'batch_qty': _wireNum(batchQty!),
    if (batchUom != null) 'batch_uom': batchUom,
    'confidence': confidence,
  };
}

class ProductionDraft extends AssistantDraft {
  const ProductionDraft({
    this.postingDatetime,
    this.lines = const [],
    this.shortageFix,
  });

  /// v6: what is missing for these lines and how to cover it.
  final AssistantShortageFix? shortageFix;

  /// `YYYY-MM-DD HH:MM:SS`; null = now.
  final String? postingDatetime;
  final List<ProductionDraftLine> lines;

  @override
  String get kind => AssistantKind.production;

  @override
  bool get isComplete => lines.isNotEmpty && lines.every((l) => l.isComplete);

  ProductionDraft copyWith({
    String? postingDatetime,
    bool clearPostingDatetime = false,
    List<ProductionDraftLine>? lines,
    AssistantShortageFix? shortageFix,
  }) => ProductionDraft(
    postingDatetime: clearPostingDatetime
        ? null
        : (postingDatetime ?? this.postingDatetime),
    lines: lines ?? this.lines,
    shortageFix: shortageFix ?? this.shortageFix,
  );

  factory ProductionDraft.fromJson(Map<String, dynamic> json) =>
      ProductionDraft(
        postingDatetime: _str(json['posting_datetime']),
        lines: _mapList(
          json['lines'],
        ).map(ProductionDraftLine.fromJson).toList(),
        shortageFix: AssistantShortageFix.tryParse(json['shortage_fix']),
      );

  @override
  Map<String, dynamic> toJson() => {
    'posting_datetime': postingDatetime,
    'lines': [for (final line in lines) line.toJson()],
    if (shortageFix != null) 'shortage_fix': shortageFix!.toJson(),
  };
}

// Inventory count -----------------------------------------------------------

class InventoryCountDraftLine {
  InventoryCountDraftLine({
    int? id,
    this.sourceText,
    this.itemCode,
    this.itemName,
    this.countedQty = 0,
    this.askUnit,
    this.enteredQty,
    this.enteredUom,
    this.uom,
    this.currentQty,
    this.units = AssistantLineUnits.none,
    this.confidence = AssistantConfidence.medium,
  }) : id = id ?? _nextLineId();

  final int id;
  final String? sourceText;
  final String? itemCode;
  final String? itemName;

  /// Null = not known (the spoken unit was not recognised); zero is a real
  /// count. Null blocks Confirm and is sent as null.
  final double? countedQty;

  /// The server's question about the unit, and what was said (all optional).
  final String? askUnit;
  final double? enteredQty;
  final String? enteredUom;
  final String? uom;

  /// The system's quantity in the warehouse (read-only, from `tabBin`), in the
  /// item's stock unit ([AssistantLineUnits.stockUom]).
  final double? currentQty;
  final AssistantLineUnits units;
  final String confidence;

  /// The unit [currentQty] is in: the stock unit, else the line's own.
  String? get currentUom => units.stockUom ?? uom;

  bool get isLowConfidence => confidence == AssistantConfidence.low;
  bool get isMatched => itemCode != null && itemCode!.isNotEmpty;

  /// Zero is a real count (the shelf is empty), so only negatives fail.
  bool get isComplete => isMatched && countedQty != null && countedQty! >= 0;

  /// A different item: its system quantity and unit are unknown until the
  /// server reads them again, so they are cleared rather than kept wrong.
  InventoryCountDraftLine withItem(String code, String? name, {String? uom}) =>
      InventoryCountDraftLine(
        id: id,
        sourceText: sourceText,
        itemCode: code,
        itemName: name,
        countedQty: countedQty,
        askUnit: askUnit,
        enteredQty: enteredQty,
        enteredUom: enteredUom,
        uom: code == itemCode ? this.uom : uom,
        currentQty: code == itemCode ? currentQty : null,
        units: code == itemCode ? units : AssistantLineUnits.none,
        confidence: AssistantConfidence.high,
      );

  InventoryCountDraftLine copyWith({
    double? countedQty,
    bool clearCountedQty = false,
  }) => InventoryCountDraftLine(
    id: id,
    sourceText: sourceText,
    itemCode: itemCode,
    itemName: itemName,
    countedQty: clearCountedQty ? null : (countedQty ?? this.countedQty),
    askUnit: askUnit,
    enteredQty: enteredQty,
    enteredUom: enteredUom,
    uom: uom,
    currentQty: currentQty,
    units: units,
    confidence: confidence,
  );

  factory InventoryCountDraftLine.fromJson(Map<String, dynamic> json) =>
      InventoryCountDraftLine(
        sourceText: _str(json['source_text']),
        itemCode: _str(json['item_code']),
        itemName: _str(json['item_name']),
        countedQty: _numOrNull(json['counted_qty']),
        askUnit: _str(json['ask_unit']),
        enteredQty: _numOrNull(json['entered_qty']),
        enteredUom: _str(json['entered_uom']),
        uom: _str(json['uom']),
        currentQty: _numOrNull(json['current_qty']),
        units: AssistantLineUnits.fromJson(json),
        confidence: _confidence(json['confidence']),
      );

  Map<String, dynamic> toJson() {
    final out = <String, dynamic>{
      'source_text': sourceText,
      'item_code': itemCode,
      'item_name': itemName,
      'counted_qty': countedQty == null ? null : _wireNum(countedQty!),
      if (askUnit != null) 'ask_unit': askUnit,
      if (enteredQty != null) 'entered_qty': _wireNum(enteredQty!),
      if (enteredUom != null) 'entered_uom': enteredUom,
      'uom': uom,
      'current_qty': currentQty == null ? null : _wireNum(currentQty!),
      'confidence': confidence,
    };
    units.addTo(out);
    return out;
  }
}

class InventoryCountDraft extends AssistantDraft {
  const InventoryCountDraft({
    this.posProfile,
    this.warehouse,
    this.postingDate,
    this.lines = const [],
  });

  final String? posProfile;
  final String? warehouse;
  final String? postingDate;
  final List<InventoryCountDraftLine> lines;

  @override
  String get kind => AssistantKind.inventoryCount;

  @override
  bool get isComplete =>
      (warehouse?.isNotEmpty ?? false) &&
      lines.isNotEmpty &&
      lines.every((l) => l.isComplete);

  InventoryCountDraft copyWith({
    String? posProfile,
    bool clearPosProfile = false,
    String? warehouse,
    String? postingDate,
    List<InventoryCountDraftLine>? lines,
  }) => InventoryCountDraft(
    posProfile: clearPosProfile ? null : (posProfile ?? this.posProfile),
    warehouse: warehouse ?? this.warehouse,
    postingDate: postingDate ?? this.postingDate,
    lines: lines ?? this.lines,
  );

  factory InventoryCountDraft.fromJson(Map<String, dynamic> json) =>
      InventoryCountDraft(
        posProfile: _str(json['pos_profile']),
        warehouse: _str(json['warehouse']),
        postingDate: _str(json['posting_date']),
        lines: _mapList(
          json['lines'],
        ).map(InventoryCountDraftLine.fromJson).toList(),
      );

  @override
  Map<String, dynamic> toJson() => {
    'pos_profile': posProfile,
    'warehouse': warehouse,
    'posting_date': postingDate,
    'lines': [for (final line in lines) line.toJson()],
  };
}

// Purchase request ----------------------------------------------------------

class PurchaseRequestLine {
  PurchaseRequestLine({
    int? id,
    this.sourceText,
    this.itemCode,
    this.itemName,
    this.qty = 0,
    this.uom,
    this.currentQty,
    this.units = AssistantLineUnits.none,
    this.confidence = AssistantConfidence.medium,
  }) : id = id ?? _nextLineId();

  final int id;
  final String? sourceText;
  final String? itemCode;
  final String? itemName;
  final double qty;
  final String? uom;

  /// What the system holds now (read-only, for context), in the stock unit.
  final double? currentQty;
  final AssistantLineUnits units;
  final String confidence;

  bool get isLowConfidence => confidence == AssistantConfidence.low;
  bool get isMatched => itemCode != null && itemCode!.isNotEmpty;
  bool get isComplete => isMatched && qty > 0;

  PurchaseRequestLine withItem(String code, String? name, {String? uom}) =>
      PurchaseRequestLine(
        id: id,
        sourceText: sourceText,
        itemCode: code,
        itemName: name,
        qty: qty,
        uom: code == itemCode ? (this.uom ?? uom) : (uom ?? this.uom),
        currentQty: code == itemCode ? currentQty : null,
        units: code == itemCode ? units : AssistantLineUnits.none,
        confidence: AssistantConfidence.high,
      );

  PurchaseRequestLine copyWith({double? qty, String? uom}) =>
      PurchaseRequestLine(
        id: id,
        sourceText: sourceText,
        itemCode: itemCode,
        itemName: itemName,
        qty: qty ?? this.qty,
        uom: uom ?? this.uom,
        currentQty: currentQty,
        units: uom == null ? units : units.forUom(uom),
        confidence: confidence,
      );

  factory PurchaseRequestLine.fromJson(Map<String, dynamic> json) =>
      PurchaseRequestLine(
        sourceText: _str(json['source_text']),
        itemCode: _str(json['item_code']),
        itemName: _str(json['item_name']),
        qty: _num(json['qty']),
        uom: _str(json['uom']),
        currentQty: _numOrNull(json['current_qty']),
        units: AssistantLineUnits.fromJson(json),
        confidence: _confidence(json['confidence']),
      );

  Map<String, dynamic> toJson() {
    final out = <String, dynamic>{
      'source_text': sourceText,
      'item_code': itemCode,
      'item_name': itemName,
      'qty': _wireNum(qty),
      'uom': uom,
      'current_qty': currentQty == null ? null : _wireNum(currentQty!),
      'confidence': confidence,
    };
    units.addTo(out);
    return out;
  }
}

class PurchaseRequestDraft extends AssistantDraft {
  const PurchaseRequestDraft({
    this.posProfile,
    this.scheduleDate,
    this.note,
    this.lines = const [],
  });

  final String? posProfile;

  /// `YYYY-MM-DD`; null = the endpoint's default.
  final String? scheduleDate;
  final String? note;
  final List<PurchaseRequestLine> lines;

  @override
  String get kind => AssistantKind.purchaseRequest;

  /// The needed-by date is before today (the endpoint refuses it).
  bool isDateInPast([DateTime? now]) {
    final date = DateTime.tryParse(scheduleDate ?? '');
    if (date == null) return false;
    final today = now ?? DateTime.now();
    return DateTime(
      date.year,
      date.month,
      date.day,
    ).isBefore(DateTime(today.year, today.month, today.day));
  }

  @override
  bool get isComplete =>
      lines.isNotEmpty && lines.every((l) => l.isComplete) && !isDateInPast();

  PurchaseRequestDraft copyWith({
    String? posProfile,
    String? scheduleDate,
    bool clearScheduleDate = false,
    String? note,
    List<PurchaseRequestLine>? lines,
  }) => PurchaseRequestDraft(
    posProfile: posProfile ?? this.posProfile,
    scheduleDate: clearScheduleDate
        ? null
        : (scheduleDate ?? this.scheduleDate),
    note: note ?? this.note,
    lines: lines ?? this.lines,
  );

  factory PurchaseRequestDraft.fromJson(Map<String, dynamic> json) =>
      PurchaseRequestDraft(
        posProfile: _str(json['pos_profile']),
        scheduleDate: _str(json['schedule_date']),
        note: _str(json['note']),
        lines: _mapList(
          json['lines'],
        ).map(PurchaseRequestLine.fromJson).toList(),
      );

  @override
  Map<String, dynamic> toJson() => {
    'pos_profile': posProfile,
    'schedule_date': scheduleDate,
    'note': note,
    'lines': [for (final line in lines) line.toJson()],
  };
}

// Supplier payment ----------------------------------------------------------

class SupplierPaymentInvoice {
  const SupplierPaymentInvoice({
    required this.name,
    this.billNo,
    this.postingDate,
    this.outstanding = 0,
    this.allocated = 0,
  });

  final String name;
  final String? billNo;
  final String? postingDate;
  final double outstanding;
  final double allocated;

  SupplierPaymentInvoice withAllocated(double value) => SupplierPaymentInvoice(
    name: name,
    billNo: billNo,
    postingDate: postingDate,
    outstanding: outstanding,
    allocated: value,
  );

  factory SupplierPaymentInvoice.fromJson(Map<String, dynamic> json) =>
      SupplierPaymentInvoice(
        name: _str(json['name']) ?? '',
        billNo: _str(json['bill_no']),
        postingDate: _str(json['posting_date']),
        outstanding: _num(json['outstanding']),
        allocated: _num(json['allocated']),
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'bill_no': billNo,
    'posting_date': postingDate,
    'outstanding': _wireNum(outstanding),
    'allocated': _wireNum(allocated),
  };
}

class SupplierPaymentDraft extends AssistantDraft {
  const SupplierPaymentDraft({
    this.supplier,
    this.supplierName,
    this.supplierText,
    this.amount = 0,
    this.paymentOption,
    this.postingDate,
    this.outstandingTotal,
    this.invoices = const [],
    this.remarks,
  });

  final String? supplier;
  final String? supplierName;
  final String? supplierText;
  final double amount;

  /// `cash` / `instapay` / `owner_loan:short` / `owner_loan:long`.
  final String? paymentOption;
  final String? postingDate;

  /// Null once the supplier was changed on the card: the server checks it
  /// again on confirm, so the client has nothing to compare with.
  final double? outstandingTotal;
  final List<SupplierPaymentInvoice> invoices;
  final String? remarks;

  @override
  String get kind => AssistantKind.supplierPayment;

  /// Money tolerance: half a piastre.
  static const _epsilon = 0.005;

  bool get exceedsOutstanding =>
      outstandingTotal != null && amount > outstandingTotal! + _epsilon;

  bool get hasNothingOutstanding =>
      outstandingTotal != null && outstandingTotal! <= _epsilon;

  @override
  bool get isComplete =>
      (supplier?.isNotEmpty ?? false) &&
      amount > 0 &&
      !exceedsOutstanding &&
      PurchaseDraft.isKnownPaymentOption(paymentOption);

  /// Oldest-first split of [value] over [invoices] (the server sends them
  /// oldest first). Pure: the same rule the server applies on confirm.
  static List<SupplierPaymentInvoice> allocate(
    List<SupplierPaymentInvoice> invoices,
    double value,
  ) {
    var left = value > 0 ? value : 0.0;
    final out = <SupplierPaymentInvoice>[];
    for (final inv in invoices) {
      final take = left <= 0
          ? 0.0
          : (left < inv.outstanding ? left : inv.outstanding);
      out.add(inv.withAllocated(double.parse(take.toStringAsFixed(2))));
      left = double.parse((left - take).toStringAsFixed(2));
    }
    return out;
  }

  SupplierPaymentDraft withAmount(double value) => SupplierPaymentDraft(
    supplier: supplier,
    supplierName: supplierName,
    supplierText: supplierText,
    amount: value,
    paymentOption: paymentOption,
    postingDate: postingDate,
    outstandingTotal: outstandingTotal,
    invoices: allocate(invoices, value),
    remarks: remarks,
  );

  /// A different supplier: the old one's invoices no longer apply.
  SupplierPaymentDraft withSupplier(String code, String? name) =>
      SupplierPaymentDraft(
        supplier: code,
        supplierName: name,
        supplierText: supplierText,
        amount: amount,
        paymentOption: paymentOption,
        postingDate: postingDate,
        remarks: remarks,
      );

  SupplierPaymentDraft copyWith({
    String? paymentOption,
    String? postingDate,
    String? remarks,
  }) => SupplierPaymentDraft(
    supplier: supplier,
    supplierName: supplierName,
    supplierText: supplierText,
    amount: amount,
    paymentOption: paymentOption ?? this.paymentOption,
    postingDate: postingDate ?? this.postingDate,
    outstandingTotal: outstandingTotal,
    invoices: invoices,
    remarks: remarks ?? this.remarks,
  );

  factory SupplierPaymentDraft.fromJson(Map<String, dynamic> json) {
    final option = _str(json['payment_option'])?.toLowerCase();
    return SupplierPaymentDraft(
      supplier: _str(json['supplier']),
      supplierName: _str(json['supplier_name']),
      supplierText: _str(json['supplier_text']),
      amount: _num(json['amount']),
      paymentOption: PurchaseDraft.isKnownPaymentOption(option) ? option : null,
      postingDate: _str(json['posting_date']),
      outstandingTotal: _numOrNull(json['outstanding_total']),
      invoices: _mapList(json['invoices'])
          .map(SupplierPaymentInvoice.fromJson)
          .where((i) => i.name.isNotEmpty)
          .toList(),
      remarks: _str(json['remarks']),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'supplier': supplier,
    'supplier_name': supplierName,
    'supplier_text': supplierText,
    'amount': _wireNum(amount),
    'payment_option': paymentOption,
    'posting_date': postingDate,
    'outstanding_total': outstandingTotal == null
        ? null
        : _wireNum(outstandingTotal!),
    'invoices': [for (final inv in invoices) inv.toJson()],
    'remarks': remarks,
  };
}

// Stock transfer ------------------------------------------------------------

class StockTransferLine {
  StockTransferLine({
    int? id,
    this.sourceText,
    this.itemCode,
    this.itemName,
    this.qty = 0,
    this.uom,
    this.availableQty,
    this.units = AssistantLineUnits.none,
    this.confidence = AssistantConfidence.medium,
  }) : id = id ?? _nextLineId();

  final int id;
  final String? sourceText;
  final String? itemCode;
  final String? itemName;
  final double qty;
  final String? uom;

  /// What the source holds, always in the item's stock unit.
  final double? availableQty;
  final AssistantLineUnits units;
  final String confidence;

  /// The quantity in stock units (what is compared with [availableQty]); the
  /// line's own unit counts as the stock unit while no factor is known.
  double get stockQty => units.stockQtyFor(qty) ?? qty;

  /// The unit [availableQty] is in (known only once the server sent it).
  String? get availableUom => units.stockUom;

  bool get isLowConfidence => confidence == AssistantConfidence.low;
  bool get isMatched => itemCode != null && itemCode!.isNotEmpty;
  bool get isComplete => isMatched && qty > 0;

  /// More than the source holds: warned about, never blocked.
  bool get exceedsAvailable =>
      availableQty != null && stockQty > availableQty! + 1e-9;

  /// A different item: the old availability does not apply.
  StockTransferLine withItem(String code, String? name, {String? uom}) =>
      StockTransferLine(
        id: id,
        sourceText: sourceText,
        itemCode: code,
        itemName: name,
        qty: qty,
        uom: code == itemCode ? (this.uom ?? uom) : (uom ?? this.uom),
        availableQty: code == itemCode ? availableQty : null,
        units: code == itemCode ? units : AssistantLineUnits.none,
        confidence: AssistantConfidence.high,
      );

  StockTransferLine copyWith({double? qty, String? uom}) => StockTransferLine(
    id: id,
    sourceText: sourceText,
    itemCode: itemCode,
    itemName: itemName,
    qty: qty ?? this.qty,
    uom: uom ?? this.uom,
    availableQty: availableQty,
    units: uom == null ? units : units.forUom(uom),
    confidence: confidence,
  );

  StockTransferLine withoutAvailability() => StockTransferLine(
    id: id,
    sourceText: sourceText,
    itemCode: itemCode,
    itemName: itemName,
    qty: qty,
    uom: uom,
    units: units,
    confidence: confidence,
  );

  factory StockTransferLine.fromJson(Map<String, dynamic> json) =>
      StockTransferLine(
        sourceText: _str(json['source_text']),
        itemCode: _str(json['item_code']),
        itemName: _str(json['item_name']),
        qty: _num(json['qty']),
        uom: _str(json['uom']),
        availableQty: _numOrNull(json['available_qty']),
        units: AssistantLineUnits.fromJson(json),
        confidence: _confidence(json['confidence']),
      );

  Map<String, dynamic> toJson() {
    final out = <String, dynamic>{
      'source_text': sourceText,
      'item_code': itemCode,
      'item_name': itemName,
      'qty': _wireNum(qty),
      'uom': uom,
      'available_qty': availableQty == null ? null : _wireNum(availableQty!),
      'confidence': confidence,
    };
    units.addTo(out);
    return out;
  }
}

class StockTransferDraft extends AssistantDraft {
  const StockTransferDraft({
    this.fromWarehouse,
    this.toWarehouse,
    this.toLabel,
    this.lines = const [],
  });

  final String? fromWarehouse;
  final String? toWarehouse;
  final String? toLabel;
  final List<StockTransferLine> lines;

  @override
  String get kind => AssistantKind.stockTransfer;

  bool get sameWarehouse =>
      fromWarehouse != null &&
      fromWarehouse!.isNotEmpty &&
      fromWarehouse == toWarehouse;

  bool get hasOverAvailable => lines.any((l) => l.exceedsAvailable);

  @override
  bool get isComplete =>
      (fromWarehouse?.isNotEmpty ?? false) &&
      (toWarehouse?.isNotEmpty ?? false) &&
      !sameWarehouse &&
      lines.isNotEmpty &&
      lines.every((l) => l.isComplete);

  /// A different source holds different stock, so the availability the server
  /// read for the old one is dropped.
  StockTransferDraft withFrom(String warehouse) => StockTransferDraft(
    fromWarehouse: warehouse,
    toWarehouse: toWarehouse,
    toLabel: toLabel,
    lines: warehouse == fromWarehouse
        ? lines
        : [for (final l in lines) l.withoutAvailability()],
  );

  StockTransferDraft withTo(String warehouse, String? label) =>
      StockTransferDraft(
        fromWarehouse: fromWarehouse,
        toWarehouse: warehouse,
        toLabel: label,
        lines: lines,
      );

  StockTransferDraft copyWith({List<StockTransferLine>? lines}) =>
      StockTransferDraft(
        fromWarehouse: fromWarehouse,
        toWarehouse: toWarehouse,
        toLabel: toLabel,
        lines: lines ?? this.lines,
      );

  factory StockTransferDraft.fromJson(Map<String, dynamic> json) =>
      StockTransferDraft(
        fromWarehouse: _str(json['from_warehouse']),
        toWarehouse: _str(json['to_warehouse']),
        toLabel: _str(json['to_label']),
        lines: _mapList(json['lines']).map(StockTransferLine.fromJson).toList(),
      );

  @override
  Map<String, dynamic> toJson() => {
    'from_warehouse': fromWarehouse,
    'to_warehouse': toWarehouse,
    'to_label': toLabel,
    'lines': [for (final line in lines) line.toJson()],
  };
}

// ── Release 2 drafts ──────────────────────────────────────────────────────

/// A text field's value on the wire: blank is null.
String? _nz(String? value) {
  final text = value?.trim();
  return text == null || text.isEmpty ? null : text;
}

bool _filled(String? value) => _nz(value) != null;

// Monthly payment -----------------------------------------------------------

class MonthlyPaymentDraft extends AssistantDraft {
  const MonthlyPaymentDraft({
    this.target,
    this.recurringExpense,
    this.expenseName,
    this.employee,
    this.employeeName,
    this.targetText,
    this.month,
    this.amount = 0,
    this.payingAccount,
    this.paymentDate,
    this.remarks,
    this.dueAmount,
    this.paidAmount,
    this.remaining,
  });

  static const targetRecurring = 'recurring';
  static const targetSalary = 'salary';

  /// `recurring` (rent, utilities...) or `salary`.
  final String? target;
  final String? recurringExpense;
  final String? expenseName;
  final String? employee;
  final String? employeeName;
  final String? targetText;

  /// `YYYY-MM`.
  final String? month;
  final double amount;
  final String? payingAccount;
  final String? paymentDate;
  final String? remarks;

  /// What the month's row says (server-filled); null once the target changed.
  final double? dueAmount;
  final double? paidAmount;
  final double? remaining;

  @override
  String get kind => AssistantKind.monthlyPayment;

  bool get isSalary => target == targetSalary;

  /// The picked row's code (expense or employee).
  String? get targetCode => isSalary ? employee : recurringExpense;
  String? get targetLabel => isSalary ? employeeName : expenseName;

  static const _epsilon = 0.005;

  /// More than what is left this month: warned about, never blocked (the
  /// server refuses an overpay itself).
  bool get exceedsRemaining =>
      remaining != null && amount > remaining! + _epsilon;

  @override
  bool get isComplete =>
      (target == targetRecurring || target == targetSalary) &&
      _filled(targetCode) &&
      _filled(month) &&
      amount > 0 &&
      _filled(payingAccount) &&
      _filled(paymentDate);

  MonthlyPaymentDraft withTarget({
    required String target,
    required String code,
    String? label,
  }) => MonthlyPaymentDraft(
    target: target,
    recurringExpense: target == targetRecurring ? code : null,
    expenseName: target == targetRecurring ? label : null,
    employee: target == targetSalary ? code : null,
    employeeName: target == targetSalary ? label : null,
    targetText: targetText,
    month: month,
    amount: amount,
    payingAccount: payingAccount,
    paymentDate: paymentDate,
    remarks: remarks,
  );

  /// Rent <-> salary: the old pick no longer applies.
  MonthlyPaymentDraft withTargetKind(String value) => MonthlyPaymentDraft(
    target: value,
    targetText: targetText,
    month: month,
    amount: amount,
    payingAccount: payingAccount,
    paymentDate: paymentDate,
    remarks: remarks,
  );

  /// A different month has different amounts due / paid.
  MonthlyPaymentDraft withMonth(String value) => MonthlyPaymentDraft(
    target: target,
    recurringExpense: recurringExpense,
    expenseName: expenseName,
    employee: employee,
    employeeName: employeeName,
    targetText: targetText,
    month: value,
    amount: amount,
    payingAccount: payingAccount,
    paymentDate: paymentDate,
    remarks: remarks,
  );

  MonthlyPaymentDraft copyWith({
    double? amount,
    String? payingAccount,
    String? paymentDate,
    String? remarks,
  }) => MonthlyPaymentDraft(
    target: target,
    recurringExpense: recurringExpense,
    expenseName: expenseName,
    employee: employee,
    employeeName: employeeName,
    targetText: targetText,
    month: month,
    amount: amount ?? this.amount,
    payingAccount: payingAccount ?? this.payingAccount,
    paymentDate: paymentDate ?? this.paymentDate,
    remarks: remarks ?? this.remarks,
    dueAmount: dueAmount,
    paidAmount: paidAmount,
    remaining: remaining,
  );

  factory MonthlyPaymentDraft.fromJson(Map<String, dynamic> json) {
    final target = _str(json['target'])?.toLowerCase();
    return MonthlyPaymentDraft(
      target: target == targetRecurring || target == targetSalary
          ? target
          : null,
      recurringExpense: _str(json['recurring_expense']),
      expenseName: _str(json['expense_name']),
      employee: _str(json['employee']),
      employeeName: _str(json['employee_name']),
      targetText: _str(json['target_text']),
      month: _str(json['month']),
      amount: _num(json['amount']),
      payingAccount: _str(json['paying_account']),
      paymentDate: _str(json['payment_date']),
      remarks: _str(json['remarks']),
      dueAmount: _numOrNull(json['due_amount']),
      paidAmount: _numOrNull(json['paid_amount']),
      remaining: _numOrNull(json['remaining']),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'target': target,
    'recurring_expense': recurringExpense,
    'expense_name': expenseName,
    'employee': employee,
    'employee_name': employeeName,
    'target_text': targetText,
    'month': month,
    'amount': _wireNum(amount),
    'paying_account': payingAccount,
    'payment_date': paymentDate,
    'remarks': _nz(remarks),
    'due_amount': dueAmount == null ? null : _wireNum(dueAmount!),
    'paid_amount': paidAmount == null ? null : _wireNum(paidAmount!),
    'remaining': remaining == null ? null : _wireNum(remaining!),
  };
}

// Journey note --------------------------------------------------------------

class JourneyNoteDraft extends AssistantDraft {
  const JourneyNoteDraft({
    this.referenceDoctype,
    this.referenceName,
    this.referenceLabel,
    this.referenceText,
    this.entryDate,
    this.entryType,
    this.note,
    this.outcome,
    this.contactPerson,
    this.contactRole,
    this.contactPhone,
    this.nextAction,
    this.nextActionDate,
    this.confidence,
  });

  /// How sure the server is of the party match (`high` / `medium` / `low`).
  final String? confidence;

  /// `Lead` / `Customer` / `Opportunity`.
  final String? referenceDoctype;
  final String? referenceName;
  final String? referenceLabel;
  final String? referenceText;
  final String? entryDate;
  final String? entryType;
  final String? note;
  final String? outcome;
  final String? contactPerson;
  final String? contactRole;
  final String? contactPhone;
  final String? nextAction;
  final String? nextActionDate;

  @override
  String get kind => AssistantKind.journeyNote;

  @override
  bool get isComplete =>
      _filled(referenceDoctype) &&
      _filled(referenceName) &&
      _filled(entryDate) &&
      _filled(note);

  /// A picked party: `Lead::<name>` / `Customer::<name>` (the `party` search).
  JourneyNoteDraft withReference(String doctype, String name, String? label) =>
      copyWith(
        referenceDoctype: doctype,
        referenceName: name,
        referenceLabel: label ?? name,
      );

  JourneyNoteDraft copyWith({
    String? referenceDoctype,
    String? referenceName,
    String? referenceLabel,
    String? entryDate,
    String? entryType,
    String? note,
    String? outcome,
    String? contactPerson,
    String? contactRole,
    String? contactPhone,
    String? nextAction,
    String? nextActionDate,
    bool clearEntryType = false,
    bool clearOutcome = false,
    bool clearNextActionDate = false,
  }) => JourneyNoteDraft(
    referenceDoctype: referenceDoctype ?? this.referenceDoctype,
    referenceName: referenceName ?? this.referenceName,
    referenceLabel: referenceLabel ?? this.referenceLabel,
    referenceText: referenceText,
    entryDate: entryDate ?? this.entryDate,
    entryType: clearEntryType ? null : (entryType ?? this.entryType),
    note: note ?? this.note,
    outcome: clearOutcome ? null : (outcome ?? this.outcome),
    contactPerson: contactPerson ?? this.contactPerson,
    contactRole: contactRole ?? this.contactRole,
    contactPhone: contactPhone ?? this.contactPhone,
    nextAction: nextAction ?? this.nextAction,
    nextActionDate: clearNextActionDate
        ? null
        : (nextActionDate ?? this.nextActionDate),
    confidence: confidence,
  );

  factory JourneyNoteDraft.fromJson(Map<String, dynamic> json) =>
      JourneyNoteDraft(
        referenceDoctype: _str(json['reference_doctype']),
        referenceName: _str(json['reference_name']),
        referenceLabel: _str(json['reference_label']),
        referenceText: _str(json['reference_text']),
        entryDate: _str(json['entry_date']),
        entryType: _str(json['entry_type']),
        note: _str(json['note']),
        outcome: _str(json['outcome']),
        contactPerson: _str(json['contact_person']),
        contactRole: _str(json['contact_role']),
        contactPhone: _str(json['contact_phone']),
        nextAction: _str(json['next_action']),
        nextActionDate: _str(json['next_action_date']),
        confidence: _str(json['confidence']),
      );

  @override
  Map<String, dynamic> toJson() => {
    'reference_doctype': referenceDoctype,
    'reference_name': referenceName,
    'reference_label': referenceLabel,
    'reference_text': referenceText,
    'entry_date': entryDate,
    'entry_type': entryType,
    'note': _nz(note),
    'outcome': outcome,
    'contact_person': _nz(contactPerson),
    'contact_role': _nz(contactRole),
    'contact_phone': _nz(contactPhone),
    'next_action': _nz(nextAction),
    'next_action_date': nextActionDate,
    if (confidence != null) 'confidence': confidence,
  };
}

// New lead ------------------------------------------------------------------

class LeadDuplicate {
  const LeadDuplicate({required this.name, this.leadName});

  final String name;
  final String? leadName;

  factory LeadDuplicate.fromJson(Map<String, dynamic> json) => LeadDuplicate(
    name: _str(json['name']) ?? '',
    leadName: _str(json['lead_name']),
  );

  Map<String, dynamic> toJson() => {'name': name, 'lead_name': leadName};
}

class NewLeadDraft extends AssistantDraft {
  const NewLeadDraft({
    this.leadName,
    this.companyName,
    this.mobileNo,
    this.primaryArea,
    this.notes,
    this.category,
    this.possibleDuplicates = const [],
  });

  final String? leadName;
  final String? companyName;
  final String? mobileNo;
  final String? primaryArea;
  final String? notes;
  final String? category;
  final List<LeadDuplicate> possibleDuplicates;

  @override
  String get kind => AssistantKind.newLead;

  @override
  bool get isComplete => _filled(leadName);

  NewLeadDraft copyWith({
    String? leadName,
    String? companyName,
    String? mobileNo,
    String? primaryArea,
    String? notes,
    String? category,
  }) => NewLeadDraft(
    leadName: leadName ?? this.leadName,
    companyName: companyName ?? this.companyName,
    mobileNo: mobileNo ?? this.mobileNo,
    primaryArea: primaryArea ?? this.primaryArea,
    notes: notes ?? this.notes,
    category: category ?? this.category,
    possibleDuplicates: possibleDuplicates,
  );

  factory NewLeadDraft.fromJson(Map<String, dynamic> json) => NewLeadDraft(
    leadName: _str(json['lead_name']),
    companyName: _str(json['company_name']),
    mobileNo: _str(json['mobile_no']),
    primaryArea: _str(json['primary_area']),
    notes: _str(json['notes']),
    category: _str(json['category']),
    possibleDuplicates: _mapList(
      json['possible_duplicates'],
    ).map(LeadDuplicate.fromJson).where((d) => d.name.isNotEmpty).toList(),
  );

  @override
  Map<String, dynamic> toJson() => {
    'lead_name': _nz(leadName),
    'company_name': _nz(companyName),
    'mobile_no': _nz(mobileNo),
    'primary_area': _nz(primaryArea),
    'notes': _nz(notes),
    'category': category,
    'possible_duplicates': [for (final d in possibleDuplicates) d.toJson()],
  };
}

// Task ----------------------------------------------------------------------

/// One subtask to create: a title, who does it, and when.
class TaskSubtaskDraft {
  TaskSubtaskDraft({
    int? id,
    this.title,
    this.assignedTo,
    this.assignedLabel,
    this.assignedText,
    this.dueDate,
  }) : id = id ?? _nextLineId();

  final int id;
  final String? title;
  final String? assignedTo;
  final String? assignedLabel;
  final String? assignedText;
  final String? dueDate;

  TaskSubtaskDraft copyWith({
    String? title,
    String? assignedTo,
    String? assignedLabel,
    String? dueDate,
    bool clearDueDate = false,
  }) => TaskSubtaskDraft(
    id: id,
    title: title ?? this.title,
    assignedTo: assignedTo ?? this.assignedTo,
    assignedLabel: assignedLabel ?? this.assignedLabel,
    assignedText: assignedText,
    dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
  );

  factory TaskSubtaskDraft.fromJson(Map<String, dynamic> json) =>
      TaskSubtaskDraft(
        title: _str(json['title']),
        assignedTo: _str(json['assigned_to']),
        assignedLabel: _str(json['assigned_label']),
        assignedText: _str(json['assigned_text']),
        dueDate: _str(json['due_date']),
      );

  Map<String, dynamic> toJson() => {
    'title': _nz(title),
    'assigned_to': assignedTo,
    'assigned_label': assignedLabel,
    'assigned_text': assignedText,
    'due_date': dueDate,
  };
}

List<TaskSubtaskDraft> _subtaskDrafts(dynamic raw) => [
  for (final r in _mapList(raw)) TaskSubtaskDraft.fromJson(r),
];

class TaskDraft extends AssistantDraft {
  const TaskDraft({
    this.title,
    this.description,
    this.assignedTo,
    this.assignedLabel,
    this.assignedText,
    this.dueDate,
    this.priority,
    this.branch,
    this.subtasks = const [],
  });

  static const priorities = <String>['Normal', 'High', 'Urgent'];

  final String? title;
  final String? description;
  final String? assignedTo;
  final String? assignedLabel;
  final String? assignedText;
  final String? dueDate;
  final String? priority;
  final String? branch;

  /// v7: the checklist created with the task (optional; none from an old server).
  final List<TaskSubtaskDraft> subtasks;

  @override
  String get kind => AssistantKind.task;

  /// A subtask without a title is not sent; one with no title blocks nothing.
  @override
  bool get isComplete => _filled(title) && _filled(assignedTo);

  TaskDraft withAssignee(String user, String? label) =>
      copyWith(assignedTo: user, assignedLabel: label ?? user);

  TaskDraft copyWith({
    String? title,
    String? description,
    String? assignedTo,
    String? assignedLabel,
    String? dueDate,
    String? priority,
    String? branch,
    bool clearBranch = false,
    bool clearDueDate = false,
    List<TaskSubtaskDraft>? subtasks,
  }) => TaskDraft(
    title: title ?? this.title,
    description: description ?? this.description,
    assignedTo: assignedTo ?? this.assignedTo,
    assignedLabel: assignedLabel ?? this.assignedLabel,
    assignedText: assignedText,
    dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
    priority: priority ?? this.priority,
    branch: clearBranch ? null : (branch ?? this.branch),
    subtasks: subtasks ?? this.subtasks,
  );

  factory TaskDraft.fromJson(Map<String, dynamic> json) => TaskDraft(
    title: _str(json['title']),
    description: _str(json['description']),
    assignedTo: _str(json['assigned_to']),
    assignedLabel: _str(json['assigned_label']),
    assignedText: _str(json['assigned_text']),
    dueDate: _str(json['due_date']),
    priority: _str(json['priority']),
    branch: _str(json['branch']),
    subtasks: _subtaskDrafts(json['subtasks']),
  );

  @override
  Map<String, dynamic> toJson() => {
    'title': _nz(title),
    'description': _nz(description),
    'assigned_to': assignedTo,
    'assigned_label': assignedLabel,
    'assigned_text': assignedText,
    'due_date': dueDate,
    'priority': priority,
    'branch': branch,
    'subtasks': [
      for (final s in subtasks)
        if (_filled(s.title)) s.toJson(),
    ],
  };
}

// Task update (v7) ----------------------------------------------------------

/// One subtask of the task being updated.
class TaskUpdateSubtask {
  const TaskUpdateSubtask({
    required this.id,
    this.title,
    this.done = false,
    this.assignedTo,
    this.assigneeLabel,
  });

  final String id;
  final String? title;
  final bool done;
  final String? assignedTo;
  final String? assigneeLabel;

  factory TaskUpdateSubtask.fromJson(Map<String, dynamic> json) =>
      TaskUpdateSubtask(
        id: _str(json['id']) ?? '',
        title: _str(json['title']),
        done: _flag(json['done']),
        assignedTo: _str(json['assigned_to']),
        assigneeLabel: _str(json['assignee_label']),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'done': done,
    'assigned_to': assignedTo,
    'assignee_label': assigneeLabel,
  };
}

/// The existing task a `task_update` acts on (read-only on the card).
class TaskUpdateTarget {
  const TaskUpdateTarget({
    this.name,
    this.title,
    this.assignee,
    this.assigneeLabel,
    this.status,
    this.dueDate,
    this.priority,
    this.subtasks = const [],
  });

  final String? name;
  final String? title;
  final String? assignee;
  final String? assigneeLabel;
  final String? status;
  final String? dueDate;
  final String? priority;
  final List<TaskUpdateSubtask> subtasks;

  bool get isPicked => name != null && name!.isNotEmpty;

  factory TaskUpdateTarget.fromJson(dynamic raw) {
    final json = _asMap(raw);
    return TaskUpdateTarget(
      name: _str(json['name']),
      title: _str(json['title']),
      assignee: _str(json['assignee']),
      assigneeLabel: _str(json['assignee_label']),
      status: _str(json['status']),
      dueDate: _str(json['due_date']),
      priority: _str(json['priority']),
      subtasks: [
        for (final s in _mapList(json['subtasks']))
          TaskUpdateSubtask.fromJson(s),
      ].where((s) => s.id.isNotEmpty).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'title': title,
    'assignee': assignee,
    'assignee_label': assigneeLabel,
    'status': status,
    'due_date': dueDate,
    'priority': priority,
    'subtasks': [for (final s in subtasks) s.toJson()],
  };
}

/// What to do to the task. Every operation is optional.
class TaskUpdateOps {
  const TaskUpdateOps({
    this.newStatus,
    this.reassignTo,
    this.reassignLabel,
    this.dueDate,
    this.priority,
    this.addSubtasks = const [],
    this.doneSubtasks = const [],
    this.comment,
    this.log,
    this.archive = false,
  });

  final String? newStatus;
  final String? reassignTo;
  final String? reassignLabel;
  final String? dueDate;
  final String? priority;
  final List<TaskSubtaskDraft> addSubtasks;
  final List<String> doneSubtasks;
  final String? comment;
  final String? log;
  final bool archive;

  bool get hasAny =>
      newStatus != null ||
      reassignTo != null ||
      dueDate != null ||
      priority != null ||
      addSubtasks.any((s) => _filled(s.title)) ||
      doneSubtasks.isNotEmpty ||
      _filled(comment) ||
      _filled(log) ||
      archive;

  TaskUpdateOps copyWith({
    String? newStatus,
    bool clearNewStatus = false,
    String? reassignTo,
    String? reassignLabel,
    bool clearReassign = false,
    String? dueDate,
    bool clearDueDate = false,
    String? priority,
    bool clearPriority = false,
    List<TaskSubtaskDraft>? addSubtasks,
    List<String>? doneSubtasks,
    String? comment,
    String? log,
    bool? archive,
  }) => TaskUpdateOps(
    newStatus: clearNewStatus ? null : (newStatus ?? this.newStatus),
    reassignTo: clearReassign ? null : (reassignTo ?? this.reassignTo),
    reassignLabel: clearReassign ? null : (reassignLabel ?? this.reassignLabel),
    dueDate: clearDueDate ? null : (dueDate ?? this.dueDate),
    priority: clearPriority ? null : (priority ?? this.priority),
    addSubtasks: addSubtasks ?? this.addSubtasks,
    doneSubtasks: doneSubtasks ?? this.doneSubtasks,
    comment: comment ?? this.comment,
    log: log ?? this.log,
    archive: archive ?? this.archive,
  );

  factory TaskUpdateOps.fromJson(dynamic raw) {
    final json = _asMap(raw);
    final done = json['done_subtasks'];
    return TaskUpdateOps(
      newStatus: _str(json['new_status']),
      reassignTo: _str(json['reassign_to']),
      reassignLabel: _str(json['reassign_label']),
      dueDate: _str(json['due_date']),
      priority: _str(json['priority']),
      addSubtasks: _subtaskDrafts(json['add_subtasks']),
      doneSubtasks: done is List
          ? [
              for (final d in done)
                if (_str(d) != null) _str(d)!,
            ]
          : const [],
      comment: _str(json['comment']),
      log: _str(json['log']),
      archive: _flag(json['archive']),
    );
  }

  Map<String, dynamic> toJson() => {
    'new_status': newStatus,
    'reassign_to': reassignTo,
    'reassign_label': reassignLabel,
    'due_date': dueDate,
    'priority': priority,
    'add_subtasks': [
      for (final s in addSubtasks)
        if (_filled(s.title)) s.toJson(),
    ],
    'done_subtasks': doneSubtasks,
    'comment': _nz(comment),
    'log': _nz(log),
    'archive': archive,
  };
}

/// "Follow up on the freezer task": changes to ONE existing task.
class TaskUpdateDraft extends AssistantDraft {
  const TaskUpdateDraft({
    this.task = const TaskUpdateTarget(),
    this.ops = const TaskUpdateOps(),
  });

  final TaskUpdateTarget task;
  final TaskUpdateOps ops;

  @override
  String get kind => AssistantKind.taskUpdate;

  @override
  bool get isComplete => task.isPicked && ops.hasAny;

  TaskUpdateDraft copyWith({TaskUpdateTarget? task, TaskUpdateOps? ops}) =>
      TaskUpdateDraft(task: task ?? this.task, ops: ops ?? this.ops);

  /// Another task: its subtasks and state are unknown until the server reads
  /// it, so the ticked subtasks (they were ids of the old task) are dropped.
  TaskUpdateDraft withTask(String name, String? title) => TaskUpdateDraft(
    task: TaskUpdateTarget(name: name, title: title),
    ops: ops.copyWith(doneSubtasks: const []),
  );

  factory TaskUpdateDraft.fromJson(Map<String, dynamic> json) =>
      TaskUpdateDraft(
        task: TaskUpdateTarget.fromJson(json['task']),
        ops: TaskUpdateOps.fromJson(json['ops']),
      );

  @override
  Map<String, dynamic> toJson() => {'task': task.toJson(), 'ops': ops.toJson()};
}

// Order note ----------------------------------------------------------------

class OrderNoteDraft extends AssistantDraft {
  const OrderNoteDraft({
    this.invoice,
    this.invoiceLabel,
    this.invoiceText,
    this.note,
  });

  final String? invoice;
  final String? invoiceLabel;
  final String? invoiceText;
  final String? note;

  @override
  String get kind => AssistantKind.orderNote;

  @override
  bool get isComplete => _filled(invoice) && _filled(note);

  OrderNoteDraft withInvoice(String name, String? label) => OrderNoteDraft(
    invoice: name,
    invoiceLabel: label ?? name,
    invoiceText: invoiceText,
    note: note,
  );

  OrderNoteDraft copyWith({String? note}) => OrderNoteDraft(
    invoice: invoice,
    invoiceLabel: invoiceLabel,
    invoiceText: invoiceText,
    note: note ?? this.note,
  );

  factory OrderNoteDraft.fromJson(Map<String, dynamic> json) => OrderNoteDraft(
    invoice: _str(json['invoice']),
    invoiceLabel: _str(json['invoice_label']),
    invoiceText: _str(json['invoice_text']),
    note: _str(json['note']),
  );

  @override
  Map<String, dynamic> toJson() => {
    'invoice': invoice,
    'invoice_label': invoiceLabel,
    'invoice_text': invoiceText,
    'note': _nz(note),
  };
}

// Label print order ---------------------------------------------------------

class LabelOrderDraft extends AssistantDraft {
  const LabelOrderDraft({
    this.label,
    this.labelText,
    this.customer,
    this.itemCode,
    this.qtySheets = 0,
    this.notes,
    this.onHand,
    this.perSheet,
    this.labelTitle,
  });

  final String? label;
  final String? labelText;
  final String? customer;
  final String? itemCode;
  final double qtySheets;
  final String? notes;
  final double? onHand;
  final double? perSheet;

  /// What the card shows for the picked label (never sent to the server).
  final String? labelTitle;

  @override
  String get kind => AssistantKind.labelOrder;

  /// The label's readable name: the picked title, else item and customer.
  String? get labelDisplay =>
      labelTitle ??
      _nz(
        [
          if (_filled(itemCode)) itemCode!,
          if (_filled(customer)) customer!,
        ].join(' · '),
      );

  @override
  bool get isComplete => _filled(label) && qtySheets > 0;

  /// A different label: its stock, customer and sheet size no longer apply.
  LabelOrderDraft withLabel(String name, String? title) => LabelOrderDraft(
    label: name,
    labelText: labelText,
    qtySheets: qtySheets,
    notes: notes,
    labelTitle: title ?? name,
  );

  LabelOrderDraft copyWith({double? qtySheets, String? notes}) =>
      LabelOrderDraft(
        label: label,
        labelText: labelText,
        customer: customer,
        itemCode: itemCode,
        qtySheets: qtySheets ?? this.qtySheets,
        notes: notes ?? this.notes,
        onHand: onHand,
        perSheet: perSheet,
        labelTitle: labelTitle,
      );

  factory LabelOrderDraft.fromJson(Map<String, dynamic> json) =>
      LabelOrderDraft(
        label: _str(json['label']),
        labelText: _str(json['label_text']),
        customer: _str(json['customer']),
        itemCode: _str(json['item_code']),
        qtySheets: _num(json['qty_sheets']),
        notes: _str(json['notes']),
        onHand: _numOrNull(json['on_hand']),
        perSheet: _numOrNull(json['per_sheet']),
      );

  @override
  Map<String, dynamic> toJson() => {
    'label': label,
    'label_text': labelText,
    'customer': customer,
    'item_code': itemCode,
    'qty_sheets': _wireNum(qtySheets),
    'notes': _nz(notes),
    'on_hand': onHand == null ? null : _wireNum(onHand!),
    'per_sheet': perSheet == null ? null : _wireNum(perSheet!),
  };
}

// Roster change -------------------------------------------------------------

class RosterChangeDraft extends AssistantDraft {
  const RosterChangeDraft({
    this.action,
    this.employee,
    this.employeeName,
    this.employeeText,
    this.date,
    this.shiftType,
    this.offType,
    this.coveredBy,
    this.coveredByName,
    this.coverShiftType,
    this.notes,
    this.repeatWeekly = false,
    this.preview,
  });

  /// "Every Friday off": the change repeats each week (Version 3).
  final bool repeatWeekly;

  /// What the weekly change will touch: the server's dry run, as a sentence.
  /// Read-only: it is never sent back.
  final String? preview;

  static const actionDayOff = 'day_off';
  static const actionShift = 'shift';

  /// `day_off` or `shift`.
  final String? action;
  final String? employee;
  final String? employeeName;
  final String? employeeText;
  final String? date;
  final String? shiftType;
  final String? offType;
  final String? coveredBy;
  final String? coveredByName;
  final String? coverShiftType;
  final String? notes;

  @override
  String get kind => AssistantKind.rosterChange;

  bool get isDayOff => action == actionDayOff;
  bool get hasCover => _filled(coveredBy);

  @override
  bool get isComplete {
    if (!_filled(employee) || !_filled(date)) return false;
    if (action == actionShift) return _filled(shiftType);
    if (action == actionDayOff) {
      if (!_filled(offType)) return false;
      if (hasCover) return coveredBy != employee && _filled(coverShiftType);
      return true;
    }
    return false;
  }

  RosterChangeDraft withEmployee(String code, String? name) =>
      copyWith(employee: code, employeeName: name ?? code);

  RosterChangeDraft withCover(String code, String? name) =>
      copyWith(coveredBy: code, coveredByName: name ?? code);

  /// Nobody covers: the cover's shift goes too.
  RosterChangeDraft withoutCover() => RosterChangeDraft(
    action: action,
    employee: employee,
    employeeName: employeeName,
    employeeText: employeeText,
    date: date,
    shiftType: shiftType,
    offType: offType,
    notes: notes,
    repeatWeekly: repeatWeekly,
    preview: preview,
  );

  RosterChangeDraft copyWith({
    String? action,
    String? employee,
    String? employeeName,
    String? date,
    String? shiftType,
    String? offType,
    String? coveredBy,
    String? coveredByName,
    String? coverShiftType,
    String? notes,
    bool? repeatWeekly,
  }) => RosterChangeDraft(
    action: action ?? this.action,
    employee: employee ?? this.employee,
    employeeName: employeeName ?? this.employeeName,
    employeeText: employeeText,
    date: date ?? this.date,
    shiftType: shiftType ?? this.shiftType,
    offType: offType ?? this.offType,
    coveredBy: coveredBy ?? this.coveredBy,
    coveredByName: coveredByName ?? this.coveredByName,
    coverShiftType: coverShiftType ?? this.coverShiftType,
    notes: notes ?? this.notes,
    repeatWeekly: repeatWeekly ?? this.repeatWeekly,
    preview: preview,
  );

  factory RosterChangeDraft.fromJson(Map<String, dynamic> json) {
    final action = _str(json['action'])?.toLowerCase();
    return RosterChangeDraft(
      action: action == actionDayOff || action == actionShift ? action : null,
      employee: _str(json['employee']),
      employeeName: _str(json['employee_name']),
      employeeText: _str(json['employee_text']),
      date: _str(json['date']),
      shiftType: _str(json['shift_type']),
      offType: _str(json['off_type']),
      coveredBy: _str(json['covered_by']),
      coveredByName: _str(json['covered_by_name']),
      coverShiftType: _str(json['cover_shift_type']),
      notes: _str(json['notes']),
      repeatWeekly: _flag(json['repeat_weekly']),
      preview: _draftPreview(json['preview']),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'action': action,
    'employee': employee,
    'employee_name': employeeName,
    'employee_text': employeeText,
    'date': date,
    'shift_type': shiftType,
    'off_type': offType,
    'covered_by': coveredBy,
    'covered_by_name': coveredByName,
    'cover_shift_type': coverShiftType,
    'notes': _nz(notes),
    if (repeatWeekly) 'repeat_weekly': true,
  };
}

// Approval (Version 3) -------------------------------------------------------

/// One pending item of an approval queue (an expense, a receipt, a handover
/// or a purchase request) the user may tick.
class ApprovalItem {
  const ApprovalItem({
    required this.name,
    this.label,
    this.amount,
    this.who,
    this.date,
    this.selected = true,
  });

  final String name;
  final String? label;
  final double? amount;
  final String? who;
  final String? date;
  final bool selected;

  ApprovalItem copyWith({bool? selected}) => ApprovalItem(
    name: name,
    label: label,
    amount: amount,
    who: who,
    date: date,
    selected: selected ?? this.selected,
  );

  factory ApprovalItem.fromJson(Map<String, dynamic> json) => ApprovalItem(
    name: _str(json['name']) ?? '',
    label: _str(json['label']),
    amount: _numOrNull(json['amount']),
    who: _str(json['who']),
    date: _str(json['date']),
    selected: json['selected'] == null ? true : _flag(json['selected']),
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'label': label,
    'amount': amount == null ? null : _wireNum(amount!),
    'who': who,
    'date': date,
    'selected': selected,
  };
}

class ApprovalDraft extends AssistantDraft {
  const ApprovalDraft({
    this.action = actionApprove,
    this.queue,
    this.reason,
    this.items = const [],
  });

  static const actionApprove = 'approve';
  static const actionReject = 'reject';

  static const queueExpense = 'expense';
  static const queueReceipt = 'receipt';
  static const queueHandover = 'handover';
  static const queuePurchaseRequest = 'purchase_request';

  /// `approve` or `reject`.
  final String action;

  /// `expense`, `receipt`, `handover` or `purchase_request`.
  final String? queue;
  final String? reason;
  final List<ApprovalItem> items;

  @override
  String get kind => AssistantKind.approval;

  bool get isReject => action == actionReject;

  List<ApprovalItem> get selectedItems => [
    for (final item in items)
      if (item.selected) item,
  ];

  @override
  bool get isComplete =>
      _filled(queue) &&
      selectedItems.isNotEmpty &&
      (!isReject || _filled(reason));

  ApprovalDraft copyWith({
    String? action,
    String? reason,
    List<ApprovalItem>? items,
  }) => ApprovalDraft(
    action: action ?? this.action,
    queue: queue,
    reason: reason ?? this.reason,
    items: items ?? this.items,
  );

  ApprovalDraft toggle(String name, bool selected) => copyWith(
    items: [
      for (final item in items)
        item.name == name ? item.copyWith(selected: selected) : item,
    ],
  );

  factory ApprovalDraft.fromJson(Map<String, dynamic> json) {
    final action = _str(json['action'])?.toLowerCase();
    return ApprovalDraft(
      action: action == actionReject ? actionReject : actionApprove,
      queue: _str(json['queue']),
      reason: _str(json['reason']),
      items: _mapList(
        json['items'],
      ).map(ApprovalItem.fromJson).where((i) => i.name.isNotEmpty).toList(),
    );
  }

  /// Only the ticked items go back: nothing unticked can be touched.
  @override
  Map<String, dynamic> toJson() => {
    'action': action,
    'queue': queue,
    'reason': isReject ? _nz(reason) : null,
    'items': [for (final item in selectedItems) item.toJson()],
  };
}

// Undo (Version 3) -----------------------------------------------------------

class UndoDraft extends AssistantDraft {
  const UndoDraft({
    this.original,
    this.originalKind,
    this.resultDoctype,
    this.resultName,
    this.label,
    this.undo,
    this.effect,
    this.reason,
    this.needsReason = false,
  });

  /// The target cannot be undone without a written reason.
  final bool needsReason;

  /// The request being undone (`AST-â€¦`).
  final String? original;
  final String? originalKind;
  final String? resultDoctype;
  final String? resultName;
  final String? label;

  /// The server's undo method key; sent back verbatim.
  final String? undo;

  /// A plain sentence of what will happen.
  final String? effect;
  final String? reason;

  @override
  String get kind => AssistantKind.undo;

  @override
  bool get isComplete =>
      _filled(original) && _filled(undo) && (!needsReason || _filled(reason));

  UndoDraft copyWith({String? reason}) => UndoDraft(
    needsReason: needsReason,
    original: original,
    originalKind: originalKind,
    resultDoctype: resultDoctype,
    resultName: resultName,
    label: label,
    undo: undo,
    effect: effect,
    reason: reason ?? this.reason,
  );

  factory UndoDraft.fromJson(Map<String, dynamic> json) => UndoDraft(
    original: _str(json['original']),
    originalKind: _str(json['original_kind']),
    resultDoctype: _str(json['result_doctype']),
    resultName: _str(json['result_name']),
    label: _str(json['label']),
    undo: _str(json['undo']),
    effect: _str(json['effect']),
    reason: _str(json['reason']),
    needsReason: _flag(json['needs_reason']),
  );

  @override
  Map<String, dynamic> toJson() => {
    'original': original,
    'original_kind': originalKind,
    'result_doctype': resultDoctype,
    'result_name': resultName,
    'label': label,
    'undo': undo,
    'effect': effect,
    'reason': _nz(reason),
    if (needsReason) 'needs_reason': true,
  };
}

// Delivery (Version 3, couriers) --------------------------------------------

class DeliveryDraft extends AssistantDraft {
  const DeliveryDraft({
    this.invoice,
    this.invoiceLabel,
    this.invoiceText,
    this.collectedAmount = 0,
    this.outstanding,
    this.recipientName,
    this.latitude,
    this.longitude,
    this.accuracyM,
    this.deliveryCodeRequired = false,
    this.deliveryCode,
  });

  /// The branch asks the customer's code at hand-over (Version 3).
  final bool deliveryCodeRequired;
  final String? deliveryCode;

  final String? invoice;
  final String? invoiceLabel;
  final String? invoiceText;
  final double collectedAmount;
  final double? outstanding;
  final String? recipientName;

  /// The courier's position when they chose to attach it (never from the model).
  final double? latitude;
  final double? longitude;
  final double? accuracyM;

  @override
  String get kind => AssistantKind.delivery;

  bool get hasLocation => latitude != null && longitude != null;

  /// What the courier says they collected is not what the order still owes.
  bool get amountDiffers =>
      outstanding != null && (collectedAmount - outstanding!).abs() > 0.009;

  @override
  bool get isComplete =>
      _filled(invoice) &&
      collectedAmount >= 0 &&
      (!deliveryCodeRequired || _filled(deliveryCode));

  DeliveryDraft copyWith({
    String? deliveryCode,
    double? collectedAmount,
    String? recipientName,
    double? latitude,
    double? longitude,
    double? accuracyM,
    bool clearLocation = false,
  }) => DeliveryDraft(
    invoice: invoice,
    invoiceLabel: invoiceLabel,
    invoiceText: invoiceText,
    collectedAmount: collectedAmount ?? this.collectedAmount,
    outstanding: outstanding,
    recipientName: recipientName ?? this.recipientName,
    deliveryCodeRequired: deliveryCodeRequired,
    deliveryCode: deliveryCode ?? this.deliveryCode,
    latitude: clearLocation ? null : (latitude ?? this.latitude),
    longitude: clearLocation ? null : (longitude ?? this.longitude),
    accuracyM: clearLocation ? null : (accuracyM ?? this.accuracyM),
  );

  factory DeliveryDraft.fromJson(Map<String, dynamic> json) => DeliveryDraft(
    invoice: _str(json['invoice']),
    invoiceLabel: _str(json['invoice_label']),
    invoiceText: _str(json['invoice_text']),
    collectedAmount: _num(json['collected_amount']),
    outstanding: _numOrNull(json['outstanding']),
    recipientName: _str(json['recipient_name']),
    latitude: _numOrNull(json['latitude']),
    longitude: _numOrNull(json['longitude']),
    accuracyM: _numOrNull(json['accuracy_m']),
    deliveryCodeRequired: _flag(json['delivery_code_required']),
    deliveryCode: _str(json['delivery_code']),
  );

  @override
  Map<String, dynamic> toJson() => {
    'invoice': invoice,
    'invoice_label': invoiceLabel,
    'invoice_text': invoiceText,
    'collected_amount': _wireNum(collectedAmount),
    'outstanding': outstanding == null ? null : _wireNum(outstanding!),
    'recipient_name': _nz(recipientName),
    'delivery_code_required': deliveryCodeRequired,
    'delivery_code': _nz(deliveryCode),
    if (hasLocation) ...{
      'latitude': latitude,
      'longitude': longitude,
      if (accuracyM != null) 'accuracy_m': accuracyM,
    },
  };
}

// Sales order (Version 3, phone / B2B order) ---------------------------------

class SalesOrderLine {
  SalesOrderLine({
    int? id,
    this.sourceText,
    this.itemCode,
    this.itemName,
    this.qty = 0,
    this.rate,
    this.confidence = AssistantConfidence.medium,
  }) : id = id ?? _nextLineId();

  final int id;
  final String? sourceText;
  final String? itemCode;
  final String? itemName;
  final double qty;

  /// The profile's selling price, read-only; null until the server prices it.
  final double? rate;
  final String confidence;

  bool get isLowConfidence => confidence == AssistantConfidence.low;
  bool get isMatched => itemCode != null && itemCode!.isNotEmpty;
  bool get isComplete => isMatched && qty > 0;
  double? get amount => rate == null ? null : rate! * qty;

  /// A different item: the old price no longer applies; the server prices the
  /// line again on confirm.
  SalesOrderLine withItem(String code, String? name, {double? rate}) =>
      SalesOrderLine(
        id: id,
        sourceText: sourceText,
        itemCode: code,
        itemName: name,
        qty: qty,
        rate: rate ?? (code == itemCode ? this.rate : null),
        confidence: AssistantConfidence.high,
      );

  SalesOrderLine copyWith({double? qty}) => SalesOrderLine(
    id: id,
    sourceText: sourceText,
    itemCode: itemCode,
    itemName: itemName,
    qty: qty ?? this.qty,
    rate: rate,
    confidence: confidence,
  );

  factory SalesOrderLine.fromJson(Map<String, dynamic> json) => SalesOrderLine(
    sourceText: _str(json['source_text']),
    itemCode: _str(json['item_code']),
    itemName: _str(json['item_name']),
    qty: _num(json['qty']),
    rate: _numOrNull(json['rate']),
    confidence: _confidence(json['confidence']),
  );

  Map<String, dynamic> toJson() => {
    'source_text': sourceText,
    'item_code': itemCode,
    'item_name': itemName,
    'qty': _wireNum(qty),
    'rate': rate == null ? null : _wireNum(rate!),
    'amount': amount == null ? null : _wireNum(amount!),
    'confidence': confidence,
  };
}

class SalesOrderDraft extends AssistantDraft {
  const SalesOrderDraft({
    this.customer,
    this.customerLabel,
    this.customerText,
    this.posProfile,
    this.lines = const [],
    this.deliveryDatetime,
    this.shippingAddress,
    this.shippingAddressLabel,
    this.pickup = false,
    this.paymentType = paymentCash,
    this.notes,
  });

  static const paymentCash = 'cash';
  static const paymentOnline = 'online';

  final String? customer;
  final String? customerLabel;
  final String? customerText;
  final String? posProfile;
  final List<SalesOrderLine> lines;

  /// `YYYY-MM-DD HH:MM:SS`.
  final String? deliveryDatetime;
  final String? shippingAddress;
  final String? shippingAddressLabel;
  final bool pickup;

  /// `cash` or `online`.
  final String paymentType;
  final String? notes;

  @override
  String get kind => AssistantKind.salesOrder;

  /// Sum of the priced lines (what the server will charge, before it prices
  /// the lines it still has to).
  double get total => lines.fold(0.0, (sum, l) => sum + (l.amount ?? 0));

  bool get hasUnpricedLine => lines.any((l) => l.isMatched && l.rate == null);

  /// A delivery without an address: the card warns, the server decides.
  bool get missingAddress => !pickup && !_filled(shippingAddress);

  @override
  bool get isComplete =>
      _filled(customer) &&
      _filled(deliveryDatetime) &&
      lines.isNotEmpty &&
      lines.every((l) => l.isComplete);

  /// Another branch prices the lines from another list: the rates go until
  /// the server prices them again.
  SalesOrderDraft withProfile(String profile) => SalesOrderDraft(
    customer: customer,
    customerLabel: customerLabel,
    customerText: customerText,
    posProfile: profile,
    lines: [
      for (final l in lines)
        SalesOrderLine(
          id: l.id,
          sourceText: l.sourceText,
          itemCode: l.itemCode,
          itemName: l.itemName,
          qty: l.qty,
          confidence: l.confidence,
        ),
    ],
    deliveryDatetime: deliveryDatetime,
    shippingAddress: shippingAddress,
    shippingAddressLabel: shippingAddressLabel,
    pickup: pickup,
    paymentType: paymentType,
    notes: notes,
  );

  SalesOrderDraft copyWith({
    String? customer,
    String? customerLabel,
    List<SalesOrderLine>? lines,
    String? deliveryDatetime,
    bool? pickup,
    String? paymentType,
    String? notes,
  }) => SalesOrderDraft(
    customer: customer ?? this.customer,
    customerLabel: customerLabel ?? this.customerLabel,
    customerText: customerText,
    posProfile: posProfile,
    lines: lines ?? this.lines,
    deliveryDatetime: deliveryDatetime ?? this.deliveryDatetime,
    // A different customer has a different address book.
    shippingAddress: customer != null && customer != this.customer
        ? null
        : shippingAddress,
    shippingAddressLabel: customer != null && customer != this.customer
        ? null
        : shippingAddressLabel,
    pickup: pickup ?? this.pickup,
    paymentType: paymentType ?? this.paymentType,
    notes: notes ?? this.notes,
  );

  factory SalesOrderDraft.fromJson(Map<String, dynamic> json) {
    final payment = _str(json['payment_type'])?.toLowerCase();
    return SalesOrderDraft(
      customer: _str(json['customer']),
      customerLabel: _str(json['customer_label']),
      customerText: _str(json['customer_text']),
      posProfile: _str(json['pos_profile']),
      lines: _mapList(json['lines']).map(SalesOrderLine.fromJson).toList(),
      deliveryDatetime: _str(json['delivery_datetime']),
      shippingAddress: _str(json['shipping_address']),
      shippingAddressLabel: _str(json['shipping_address_label']),
      pickup: _flag(json['pickup']),
      paymentType: payment == paymentOnline ? paymentOnline : paymentCash,
      notes: _str(json['notes']),
    );
  }

  @override
  Map<String, dynamic> toJson() => {
    'customer': customer,
    'customer_label': customerLabel,
    'customer_text': customerText,
    'pos_profile': posProfile,
    'lines': [for (final line in lines) line.toJson()],
    'delivery_datetime': deliveryDatetime,
    'shipping_address': shippingAddress,
    'shipping_address_label': shippingAddressLabel,
    'pickup': pickup ? 1 : 0,
    'payment_type': paymentType,
    'total': _wireNum(total),
    'notes': _nz(notes),
  };
}

// Answers (ask / briefing) ---------------------------------------------------

/// One lookup the assistant made, for the "how I worked it out" fold.
class AssistantTool {
  const AssistantTool({required this.name, required this.summary});

  final String name;
  final String summary;

  factory AssistantTool.fromJson(Map<String, dynamic> json) => AssistantTool(
    name: _str(json['name']) ?? '',
    summary: _str(json['summary']) ?? '',
  );
}

List<AssistantTool> _toolList(dynamic value) => [
  for (final row in _mapList(value))
    if ((_str(row['summary']) ?? _str(row['name'])) != null)
      AssistantTool.fromJson(row),
];

/// One titled block of the morning briefing.
class AssistantBriefingSection {
  const AssistantBriefingSection({required this.title, required this.rows});

  final String title;
  final List<AssistantValueRow> rows;

  factory AssistantBriefingSection.fromJson(Map<String, dynamic> json) =>
      AssistantBriefingSection(
        title: _str(json['title']) ?? '',
        rows: _mapList(json['rows'])
            .map(AssistantValueRow.fromJson)
            .where((r) => r.label.isNotEmpty || r.value.isNotEmpty)
            .toList(),
      );
}

/// `jarz_pos.api.assistant.briefing`.
class AssistantBriefing {
  const AssistantBriefing({
    this.answer,
    this.say,
    this.rows = const [],
    this.tools = const [],
    this.sections = const [],
  });

  final String? answer;
  final String? say;
  final List<AssistantValueRow> rows;
  final List<AssistantTool> tools;
  final List<AssistantBriefingSection> sections;

  bool get isEmpty =>
      sections.isEmpty && rows.isEmpty && (answer ?? '').isEmpty;

  factory AssistantBriefing.fromJson(Map<String, dynamic> json) =>
      AssistantBriefing(
        answer: _str(json['answer']),
        say: _str(json['say']),
        rows: _mapList(json['rows'])
            .map(AssistantValueRow.fromJson)
            .where((r) => r.label.isNotEmpty || r.value.isNotEmpty)
            .toList(),
        tools: _toolList(json['tools']),
        sections: _mapList(json['sections'])
            .map(AssistantBriefingSection.fromJson)
            .where((s) => s.title.isNotEmpty || s.rows.isNotEmpty)
            .toList(),
      );
}

// Item search (G2) ----------------------------------------------------------

/// One row of `jarz_pos.api.assistant.search_items`.
class AssistantItemHit {
  const AssistantItemHit({
    required this.itemCode,
    required this.itemName,
    this.stockUom,
    this.uoms = const [],
    this.bomName,
    this.rate,
  });

  /// `sales_order` searches: the profile's selling price.
  final double? rate;

  final String itemCode;
  final String itemName;
  final String? stockUom;
  final List<String> uoms;
  final String? bomName;

  factory AssistantItemHit.fromJson(Map<String, dynamic> json) {
    final code = _str(json['item_code']) ?? '';
    final rawUoms = json['uoms'];
    return AssistantItemHit(
      itemCode: code,
      itemName: _str(json['item_name']) ?? code,
      stockUom: _str(json['stock_uom']),
      uoms: rawUoms is List
          ? [
              for (final u in rawUoms)
                if (_str(u is Map ? u['uom'] : u) != null)
                  _str(u is Map ? u['uom'] : u)!,
            ]
          : const [],
      bomName: _str(json['bom_name']),
      rate: _numOrNull(json['rate']),
    );
  }
}

// ── Interpret / confirm results ───────────────────────────────────────────

class AssistantStockRow {
  const AssistantStockRow({
    this.itemCode,
    this.itemName,
    this.warehouse,
    this.qty = 0,
    this.uom,
  });

  final String? itemCode;
  final String? itemName;
  final String? warehouse;
  final double qty;
  final String? uom;

  String get displayName => itemName ?? itemCode ?? '';

  factory AssistantStockRow.fromJson(Map<String, dynamic> json) =>
      AssistantStockRow(
        itemCode: _str(json['item_code']),
        itemName: _str(json['item_name']),
        warehouse: _str(json['warehouse']),
        qty: _num(json['qty']),
        uom: _str(json['uom']),
      );
}

/// The weekly dry run of a roster draft: `{text, ...}`, a string or lines.
String? _draftPreview(dynamic value) =>
    value is Map ? _str(value['text']) : _previewText(value);

/// A preview as one text: a string, or a list of lines.
String? _previewText(dynamic value) {
  if (value is List) {
    final lines = [
      for (final v in value)
        if (_str(v) != null) _str(v)!,
    ];
    return lines.isEmpty ? null : lines.join('\n');
  }
  return _str(value);
}

/// One `{label, value}` row of a business answer.
class AssistantValueRow {
  const AssistantValueRow({required this.label, required this.value});

  final String label;
  final String value;

  factory AssistantValueRow.fromJson(Map<String, dynamic> json) =>
      AssistantValueRow(
        label: _str(json['label']) ?? '',
        value: _str(json['value']) ?? '',
      );
}

/// A failed production request may carry `shortage_fix` beside its draft
/// instead of inside it; the card reads it from the draft either way.
AssistantDraft? _withTopLevelShortage(AssistantDraft? draft, dynamic raw) {
  if (draft is! ProductionDraft || draft.shortageFix != null) return draft;
  final fix = AssistantShortageFix.tryParse(raw);
  return fix == null ? draft : draft.copyWith(shortageFix: fix);
}

class AssistantInterpretResult {
  const AssistantInterpretResult({
    required this.request,
    required this.kind,
    this.transcript,
    this.answer,
    this.warnings = const [],
    this.draft,
    this.rows = const [],
    this.valueRows = const [],
    this.status,
    this.say,
    this.batch,
    this.more = const [],
    this.askBack,
    this.tools = const [],
    this.preview,
    this.resultDoctype,
    this.resultName,
    this.thread,
    this.createdAt,
    this.inputText,
    this.hasImage = false,
    this.imageCount = 0,
    this.error,
  });

  /// How many photos came with the request (v8 addendum A; 1 on a server that
  /// only sends `has_image`).
  final int imageCount;

  /// The conversation this request belongs to (v8; null on an older server).
  final String? thread;

  /// `YYYY-MM-DD HH:MM:SS` (v8), what the history shows as the time.
  final String? createdAt;

  /// What the user typed (v8); a voice note's words are in [transcript].
  final String? inputText;

  /// The request came with a photo (v8).
  final bool hasImage;

  /// ONE short question when a required field is missing or ambiguous
  /// (Version 3); the card shows it and offers a voice reply.
  final String? askBack;

  /// What an `ask` answer looked up, for the "how I worked it out" fold.
  final List<AssistantTool> tools;

  /// What a weekly roster change will touch (the server's dry run).
  final String? preview;

  /// A request that is already posted (a deep link opened later).
  final String? resultDoctype;
  final String? resultName;

  bool get isConfirmed => status?.toLowerCase() == 'confirmed';
  bool get isDiscarded => status?.toLowerCase() == 'discarded';
  bool get isFailed => status?.toLowerCase() == 'failed';

  /// Why a request failed, when the server says (v8).
  final String? error;

  /// The request's status when the server sends it (`Draft`, `Answered`...).
  final String? status;

  /// An answer, not a draft (G3): no confirm UI, whatever else came with it.
  bool get isAnswered => status?.toLowerCase() == 'answered';

  /// `AST-YYYY-#####`, passed back to confirm / discard.
  final String request;
  final String kind;
  final String? transcript;
  final String? answer;
  final List<String> warnings;
  final AssistantDraft? draft;

  /// Stock rows of a stock question.
  final List<AssistantStockRow> rows;

  /// `{label, value}` rows of a business question.
  final List<AssistantValueRow> valueRows;

  /// One short sentence to read out loud (Release 2).
  final String? say;

  /// The first request's name when one voice note made several actions.
  final String? batch;

  /// The further actions of the same note, in the order said (Release 2).
  final List<AssistantInterpretResult> more;

  bool get hasDraft => draft != null && !isAnswered;

  /// What to speak for this action: its `say`, else the answer it shows.
  String? get spoken => say ?? askBack ?? (isAnswered ? answer : null);

  factory AssistantInterpretResult.fromJson(Map<String, dynamic> json) {
    final kind = _str(json['kind']) ?? AssistantKind.unsupported;
    final warnings = json['warnings'];
    final rawRows = _mapList(json['rows']);
    final business =
        kind == AssistantKind.businessQuestion || kind == AssistantKind.ask;
    return AssistantInterpretResult(
      request: _str(json['request']) ?? '',
      kind: kind,
      transcript: _str(json['transcript']),
      answer: _str(json['answer']),
      warnings: warnings is List
          ? [
              for (final w in warnings)
                if (_str(w) != null) _str(w)!,
            ]
          : const [],
      draft: _withTopLevelShortage(
        AssistantDraft.fromJson(kind, json['draft']),
        json['shortage_fix'],
      ),
      rows: business
          ? const []
          : rawRows.map(AssistantStockRow.fromJson).toList(),
      valueRows: business
          ? rawRows
                .map(AssistantValueRow.fromJson)
                .where((r) => r.label.isNotEmpty || r.value.isNotEmpty)
                .toList()
          : const [],
      status: _str(json['status']),
      say: _str(json['say']),
      batch: _str(json['batch']),
      more: [
        for (final item in _mapList(json['more']))
          AssistantInterpretResult.fromJson(item),
      ],
      askBack: _str(json['ask_back']),
      tools: _toolList(json['tools']),
      preview: _previewText(json['preview']),
      resultDoctype: _str(json['result_doctype']),
      resultName: _str(json['result_name']),
      thread: _str(json['thread']),
      createdAt: _str(json['created_at']),
      inputText: _str(json['input_text']),
      hasImage: _flag(json['has_image']),
      error: _str(json['error']),
      imageCount:
          _intOrNull(json['image_count']) ?? (_flag(json['has_image']) ? 1 : 0),
    );
  }

  /// This action followed by [more]: the cards the screen shows, in order.
  List<AssistantInterpretResult> get allActions => [this, ...more];
}

/// One photo of a message: base64 [data] (no data: prefix) and its [mime].
class AssistantImageInput {
  const AssistantImageInput({required this.data, required this.mime});

  final String data;
  final String mime;

  Map<String, String> toJson() => {'data': data, 'mime': mime};
}

/// One row of `jarz_pos.api.assistant.threads` (v8): a conversation.
class AssistantThreadSummary {
  const AssistantThreadSummary({
    required this.thread,
    this.title = '',
    this.lastAt,
    this.count = 1,
    this.lastKind,
    this.lastStatus,
    this.preview = '',
  });

  final String thread;

  /// The first message; empty when it had no text (show the kind label).
  final String title;
  final String? lastAt;
  final int count;
  final String? lastKind;
  final String? lastStatus;
  final String preview;

  factory AssistantThreadSummary.fromJson(Map<String, dynamic> json) =>
      AssistantThreadSummary(
        thread: _str(json['thread']) ?? '',
        title: _str(json['title']) ?? '',
        lastAt: _str(json['last_at']),
        count: _intOrNull(json['count']) ?? 1,
        lastKind: _str(json['last_kind']),
        lastStatus: _str(json['last_status']),
        preview: _str(json['preview']) ?? '',
      );
}

/// One page of the history list.
class AssistantThreadPage {
  const AssistantThreadPage({this.threads = const [], this.hasMore = false});

  final List<AssistantThreadSummary> threads;
  final bool hasMore;

  factory AssistantThreadPage.fromJson(Map<String, dynamic> json) =>
      AssistantThreadPage(
        threads: [
          for (final row in _mapList(json['threads']))
            AssistantThreadSummary.fromJson(row),
        ].where((t) => t.thread.isNotEmpty).toList(),
        hasMore: _flag(json['has_more']),
      );
}

/// `get_thread`: every turn of a conversation, oldest first.
class AssistantThreadDetail {
  const AssistantThreadDetail({required this.thread, this.turns = const []});

  final String thread;
  final List<AssistantInterpretResult> turns;

  factory AssistantThreadDetail.fromJson(Map<String, dynamic> json) =>
      AssistantThreadDetail(
        thread: _str(json['thread']) ?? '',
        turns: [
          for (final row in _mapList(json['turns']))
            AssistantInterpretResult.fromJson(row),
        ],
      );
}

/// One row of `jarz_pos.api.assistant.search_refs`.
class AssistantRefHit {
  const AssistantRefHit({required this.value, required this.label, this.sub});

  final String value;
  final String label;
  final String? sub;

  factory AssistantRefHit.fromJson(Map<String, dynamic> json) {
    final value = _str(json['value']) ?? '';
    return AssistantRefHit(
      value: value,
      label: _str(json['label']) ?? value,
      sub: _str(json['sub'] ?? json['description']),
    );
  }
}

class AssistantConfirmResult {
  const AssistantConfirmResult({
    required this.ok,
    required this.request,
    required this.kind,
    this.resultDoctype,
    this.resultName,
    this.message,
    this.alreadyConfirmed = false,
    this.itemResults = const [],
  });

  /// One line per item of a multi-item confirm (approvals): done or failed.
  final List<AssistantItemResult> itemResults;

  final bool ok;

  /// The request had been confirmed before (a retried confirm): the stored
  /// result is returned and nothing was posted again. `result` is null then.
  final bool alreadyConfirmed;
  final String request;
  final String kind;
  final String? resultDoctype;
  final String? resultName;
  final String? message;

  factory AssistantConfirmResult.fromJson(Map<String, dynamic> json) =>
      AssistantConfirmResult(
        ok: json['ok'] == null ? true : _flag(json['ok']),
        request: _str(json['request']) ?? '',
        kind: _str(json['kind']) ?? '',
        resultDoctype: _str(json['result_doctype']),
        resultName: _str(json['result_name']),
        message: _str(json['message']),
        alreadyConfirmed: _flag(json['already_confirmed']),
        itemResults: [
          for (final row in _mapList(
            _asMap(json['result'])['items'] ?? json['items'],
          ))
            AssistantItemResult.fromJson(row),
        ],
      );
}

/// The outcome of one item of an approval confirm.
class AssistantItemResult {
  const AssistantItemResult({
    required this.name,
    required this.ok,
    this.label,
    this.message,
  });

  final String name;
  final bool ok;
  final String? label;
  final String? message;

  factory AssistantItemResult.fromJson(Map<String, dynamic> json) =>
      AssistantItemResult(
        name: _str(json['name']) ?? '',
        label: _str(json['label']),
        ok: json['ok'] == null
            ? _str(json['error']) == null
            : _flag(json['ok']),
        message: _str(json['error']) ?? _str(json['message']),
      );
}

// Cash transfer (V4) --------------------------------------------------------

/// "Move 5000 from the Nasr City drawer to the bank". Both sides are picked
/// from `bootstrap.cash_accounts`; the labels and balances are what the server
/// looked up and are sent back untouched.
class CashTransferDraft extends AssistantDraft {
  const CashTransferDraft({
    this.fromAccount,
    this.fromLabel,
    this.fromBalance,
    this.toAccount,
    this.toLabel,
    this.toBalance,
    this.amount = 0,
    this.postingDate,
    this.remark,
  });

  final String? fromAccount;
  final String? fromLabel;
  final double? fromBalance;
  final String? toAccount;
  final String? toLabel;
  final double? toBalance;
  final double amount;

  /// `YYYY-MM-DD`; null = the endpoint's default (today).
  final String? postingDate;
  final String? remark;

  @override
  String get kind => AssistantKind.cashTransfer;

  /// Both sides are the same account: the server refuses it.
  bool get sameAccount => _filled(fromAccount) && fromAccount == toAccount;

  static const _epsilon = 0.005;

  /// More than the source holds: warned about, never blocked.
  bool get exceedsBalance =>
      fromBalance != null && amount > fromBalance! + _epsilon;

  @override
  bool get isComplete =>
      _filled(fromAccount) && _filled(toAccount) && !sameAccount && amount > 0;

  /// A new source account: its label and balance replace the old ones.
  CashTransferDraft withFrom(AssistantCashAccount account) => CashTransferDraft(
    fromAccount: account.account,
    fromLabel: account.label,
    fromBalance: account.balance,
    toAccount: toAccount,
    toLabel: toLabel,
    toBalance: toBalance,
    amount: amount,
    postingDate: postingDate,
    remark: remark,
  );

  CashTransferDraft withTo(AssistantCashAccount account) => CashTransferDraft(
    fromAccount: fromAccount,
    fromLabel: fromLabel,
    fromBalance: fromBalance,
    toAccount: account.account,
    toLabel: account.label,
    toBalance: account.balance,
    amount: amount,
    postingDate: postingDate,
    remark: remark,
  );

  CashTransferDraft copyWith({
    double? amount,
    String? postingDate,
    String? remark,
  }) => CashTransferDraft(
    fromAccount: fromAccount,
    fromLabel: fromLabel,
    fromBalance: fromBalance,
    toAccount: toAccount,
    toLabel: toLabel,
    toBalance: toBalance,
    amount: amount ?? this.amount,
    postingDate: postingDate ?? this.postingDate,
    remark: remark ?? this.remark,
  );

  factory CashTransferDraft.fromJson(Map<String, dynamic> json) =>
      CashTransferDraft(
        fromAccount: _str(json['from_account']),
        fromLabel: _str(json['from_label']),
        fromBalance: _numOrNull(json['from_balance']),
        toAccount: _str(json['to_account']),
        toLabel: _str(json['to_label']),
        toBalance: _numOrNull(json['to_balance']),
        amount: _num(json['amount']),
        postingDate: _str(json['posting_date']),
        remark: _str(json['remark']),
      );

  @override
  Map<String, dynamic> toJson() => {
    'from_account': fromAccount,
    'from_label': fromLabel,
    'from_balance': fromBalance == null ? null : _wireNum(fromBalance!),
    'to_account': toAccount,
    'to_label': toLabel,
    'to_balance': toBalance == null ? null : _wireNum(toBalance!),
    'amount': _wireNum(amount),
    'posting_date': postingDate,
    'remark': _nz(remark),
  };
}
