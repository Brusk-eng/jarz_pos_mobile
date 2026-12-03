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
  static const stockQuestion = 'stock_question';
  static const unsupported = 'unsupported';

  /// The kinds a user can pick on a chip, in display order. `unsupported` is
  /// only ever an answer.
  static const selectable = <String>[
    purchaseInvoice,
    expense,
    production,
    inventoryCount,
    stockQuestion,
  ];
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
    value == value.roundToDouble() && value.abs() < 1e15 ? value.toInt() : value;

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

class AssistantBootstrap {
  const AssistantBootstrap({
    required this.kinds,
    required this.posProfiles,
    this.today,
    this.maxAudioSeconds = 120,
  });

  /// kind -> allowed. Only `true` entries are offered.
  final Map<String, bool> kinds;
  final List<AssistantPosProfile> posProfiles;
  final String? today;
  final int maxAudioSeconds;

  /// The selectable kinds this user may ask for, in chip order.
  List<String> get allowedKinds => [
        for (final kind in AssistantKind.selectable)
          if (kinds[kind] == true) kind,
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
    );
  }
}

// ── Drafts ────────────────────────────────────────────────────────────────

/// One of the four editable drafts. [toJson] is exactly what `confirm` takes.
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
    this.confidence = AssistantConfidence.medium,
  }) : id = id ?? _nextLineId();

  final int id;
  final String? sourceText;
  final String? itemCode;
  final String? itemName;
  final double qty;
  final String? uom;
  final double rate;
  final String confidence;

  double get amount => qty * rate;
  bool get isLowConfidence => confidence == AssistantConfidence.low;
  bool get isMatched => itemCode != null && itemCode!.isNotEmpty;
  bool get isComplete => isMatched && qty > 0 && rate >= 0;

  PurchaseDraftLine copyWith({
    String? itemCode,
    String? itemName,
    double? qty,
    String? uom,
    double? rate,
    String? confidence,
  }) =>
      PurchaseDraftLine(
        id: id,
        sourceText: sourceText,
        itemCode: itemCode ?? this.itemCode,
        itemName: itemName ?? this.itemName,
        qty: qty ?? this.qty,
        uom: uom ?? this.uom,
        rate: rate ?? this.rate,
        confidence: confidence ?? this.confidence,
      );

  factory PurchaseDraftLine.fromJson(Map<String, dynamic> json) =>
      PurchaseDraftLine(
        sourceText: _str(json['source_text']),
        itemCode: _str(json['item_code']),
        itemName: _str(json['item_name']),
        qty: _num(json['qty']),
        uom: _str(json['uom']),
        rate: _num(json['rate']),
        confidence: _confidence(json['confidence']),
      );

  Map<String, dynamic> toJson() => {
        'source_text': sourceText,
        'item_code': itemCode,
        'item_name': itemName,
        'qty': _wireNum(qty),
        'uom': uom,
        'rate': _wireNum(rate),
        'amount': _wireNum(amount),
        'confidence': confidence,
      };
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
    this.lines = const [],
  });

  final String? supplier;
  final String? supplierName;
  final String? supplierText;
  final String? billNo;
  final String? billDate;
  final String? postingDate;
  final bool isPaid;

  /// `cash` / `instapay`; only meaningful when [isPaid].
  final String? paymentOption;
  final String? remarks;
  final double? totalOnDocument;
  final List<PurchaseDraftLine> lines;

  static const paymentCash = 'cash';
  static const paymentInstapay = 'instapay';

  @override
  String get kind => AssistantKind.purchaseInvoice;

  double get computedTotal =>
      lines.fold<double>(0, (sum, line) => sum + line.amount);

  /// The printed total differs from the lines by more than half a pound.
  bool get totalMismatch =>
      totalOnDocument != null &&
      (totalOnDocument! - computedTotal).abs() > 0.5;

  @override
  bool get isComplete =>
      (supplier?.isNotEmpty ?? false) &&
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
    List<PurchaseDraftLine>? lines,
  }) =>
      PurchaseDraft(
        supplier: supplier ?? this.supplier,
        supplierName: supplierName ?? this.supplierName,
        supplierText: supplierText,
        billNo: billNo ?? this.billNo,
        billDate: billDate ?? this.billDate,
        postingDate: postingDate ?? this.postingDate,
        isPaid: isPaid ?? this.isPaid,
        paymentOption: clearPaymentOption
            ? null
            : (paymentOption ?? this.paymentOption),
        remarks: remarks ?? this.remarks,
        totalOnDocument: totalOnDocument,
        lines: lines ?? this.lines,
      );

  factory PurchaseDraft.fromJson(Map<String, dynamic> json) {
    final option = _str(json['payment_option'])?.toLowerCase();
    return PurchaseDraft(
      supplier: _str(json['supplier']),
      supplierName: _str(json['supplier_name']),
      supplierText: _str(json['supplier_text']),
      billNo: _str(json['bill_no']),
      billDate: _str(json['bill_date']),
      postingDate: _str(json['posting_date']),
      isPaid: _flag(json['is_paid']),
      paymentOption:
          option == paymentCash || option == paymentInstapay ? option : null,
      remarks: _str(json['remarks']),
      totalOnDocument: _numOrNull(json['total_on_document']),
      lines: _mapList(json['lines']).map(PurchaseDraftLine.fromJson).toList(),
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
        'total_on_document':
            totalOnDocument == null ? null : _wireNum(totalOnDocument!),
        'lines': [for (final line in lines) line.toJson()],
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
  }) =>
      ExpenseDraft(
        amount: amount ?? this.amount,
        reasonAccount: reasonAccount ?? this.reasonAccount,
        reasonLabel: reasonLabel ?? this.reasonLabel,
        expenseDate: expenseDate ?? this.expenseDate,
        remarks: remarks ?? this.remarks,
        posProfile: clearPosProfile ? null : (posProfile ?? this.posProfile),
        payingAccount:
            clearPayingAccount ? null : (payingAccount ?? this.payingAccount),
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
    this.confidence = AssistantConfidence.medium,
  }) : id = id ?? _nextLineId();

  final int id;
  final String? sourceText;
  final String? itemCode;
  final String? itemName;
  final double qty;
  final String? bomName;
  final String? stockUom;
  final String confidence;

  bool get isLowConfidence => confidence == AssistantConfidence.low;
  bool get isMatched => itemCode != null && itemCode!.isNotEmpty;
  bool get isComplete => isMatched && qty > 0;

  /// A picked item replaces the server's BOM (it belonged to the old item);
  /// the server resolves the active default BOM again on confirm.
  ProductionDraftLine withItem(String code, String? name, {String? stockUom}) =>
      ProductionDraftLine(
        id: id,
        sourceText: sourceText,
        itemCode: code,
        itemName: name,
        qty: qty,
        bomName: code == itemCode ? bomName : null,
        stockUom: stockUom ?? (code == itemCode ? this.stockUom : null),
        confidence: AssistantConfidence.high,
      );

  ProductionDraftLine copyWith({double? qty}) => ProductionDraftLine(
        id: id,
        sourceText: sourceText,
        itemCode: itemCode,
        itemName: itemName,
        qty: qty ?? this.qty,
        bomName: bomName,
        stockUom: stockUom,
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
        confidence: _confidence(json['confidence']),
      );

  Map<String, dynamic> toJson() => {
        'source_text': sourceText,
        'item_code': itemCode,
        'item_name': itemName,
        'qty': _wireNum(qty),
        'bom_name': bomName,
        'stock_uom': stockUom,
        'confidence': confidence,
      };
}

class ProductionDraft extends AssistantDraft {
  const ProductionDraft({this.postingDatetime, this.lines = const []});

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
  }) =>
      ProductionDraft(
        postingDatetime: clearPostingDatetime
            ? null
            : (postingDatetime ?? this.postingDatetime),
        lines: lines ?? this.lines,
      );

  factory ProductionDraft.fromJson(Map<String, dynamic> json) =>
      ProductionDraft(
        postingDatetime: _str(json['posting_datetime']),
        lines:
            _mapList(json['lines']).map(ProductionDraftLine.fromJson).toList(),
      );

  @override
  Map<String, dynamic> toJson() => {
        'posting_datetime': postingDatetime,
        'lines': [for (final line in lines) line.toJson()],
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
    this.uom,
    this.currentQty,
    this.confidence = AssistantConfidence.medium,
  }) : id = id ?? _nextLineId();

  final int id;
  final String? sourceText;
  final String? itemCode;
  final String? itemName;
  final double countedQty;
  final String? uom;

  /// The system's quantity in the warehouse (read-only, from `tabBin`).
  final double? currentQty;
  final String confidence;

  bool get isLowConfidence => confidence == AssistantConfidence.low;
  bool get isMatched => itemCode != null && itemCode!.isNotEmpty;

  /// Zero is a real count (the shelf is empty), so only negatives fail.
  bool get isComplete => isMatched && countedQty >= 0;

  /// A different item: its system quantity and unit are unknown until the
  /// server reads them again, so they are cleared rather than kept wrong.
  InventoryCountDraftLine withItem(String code, String? name, {String? uom}) =>
      InventoryCountDraftLine(
        id: id,
        sourceText: sourceText,
        itemCode: code,
        itemName: name,
        countedQty: countedQty,
        uom: code == itemCode ? this.uom : uom,
        currentQty: code == itemCode ? currentQty : null,
        confidence: AssistantConfidence.high,
      );

  InventoryCountDraftLine copyWith({double? countedQty}) =>
      InventoryCountDraftLine(
        id: id,
        sourceText: sourceText,
        itemCode: itemCode,
        itemName: itemName,
        countedQty: countedQty ?? this.countedQty,
        uom: uom,
        currentQty: currentQty,
        confidence: confidence,
      );

  factory InventoryCountDraftLine.fromJson(Map<String, dynamic> json) =>
      InventoryCountDraftLine(
        sourceText: _str(json['source_text']),
        itemCode: _str(json['item_code']),
        itemName: _str(json['item_name']),
        countedQty: _num(json['counted_qty']),
        uom: _str(json['uom']),
        currentQty: _numOrNull(json['current_qty']),
        confidence: _confidence(json['confidence']),
      );

  Map<String, dynamic> toJson() => {
        'source_text': sourceText,
        'item_code': itemCode,
        'item_name': itemName,
        'counted_qty': _wireNum(countedQty),
        'uom': uom,
        'current_qty': currentQty == null ? null : _wireNum(currentQty!),
        'confidence': confidence,
      };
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
    String? warehouse,
    String? postingDate,
    List<InventoryCountDraftLine>? lines,
  }) =>
      InventoryCountDraft(
        posProfile: posProfile ?? this.posProfile,
        warehouse: warehouse ?? this.warehouse,
        postingDate: postingDate ?? this.postingDate,
        lines: lines ?? this.lines,
      );

  factory InventoryCountDraft.fromJson(Map<String, dynamic> json) =>
      InventoryCountDraft(
        posProfile: _str(json['pos_profile']),
        warehouse: _str(json['warehouse']),
        postingDate: _str(json['posting_date']),
        lines: _mapList(json['lines'])
            .map(InventoryCountDraftLine.fromJson)
            .toList(),
      );

  @override
  Map<String, dynamic> toJson() => {
        'pos_profile': posProfile,
        'warehouse': warehouse,
        'posting_date': postingDate,
        'lines': [for (final line in lines) line.toJson()],
      };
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

class AssistantInterpretResult {
  const AssistantInterpretResult({
    required this.request,
    required this.kind,
    this.transcript,
    this.answer,
    this.warnings = const [],
    this.draft,
    this.rows = const [],
  });

  /// `AST-YYYY-#####`, passed back to confirm / discard.
  final String request;
  final String kind;
  final String? transcript;
  final String? answer;
  final List<String> warnings;
  final AssistantDraft? draft;
  final List<AssistantStockRow> rows;

  bool get hasDraft => draft != null;

  factory AssistantInterpretResult.fromJson(Map<String, dynamic> json) {
    final kind = _str(json['kind']) ?? AssistantKind.unsupported;
    final warnings = json['warnings'];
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
      draft: AssistantDraft.fromJson(kind, json['draft']),
      rows: _mapList(json['rows']).map(AssistantStockRow.fromJson).toList(),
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
  });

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
      );
}
