// Answers of `resolve_order_ref`, `get_receipt_targets` and
// `attach_receipt_from_chat` (jarz_pos.api.chat).

String? _s(dynamic v) {
  if (v == null) return null;
  final t = v.toString();
  return t.isEmpty ? null : t;
}

bool _b(dynamic v) => v == true || v == 1 || v == '1' || v == 'true';

double? _d(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse(v?.toString() ?? '');
}

/// `resolve_order_ref`: the order a typed number / invoice name points to.
class ChatResolvedOrder {
  const ChatResolvedOrder({
    required this.found,
    this.salesInvoice,
    this.orderNumber,
    this.customer,
    this.customerName,
    this.postingDate,
    this.state,
    this.posProfile,
    this.docstatus,
    this.belongsToChatCustomer = true,
  });

  final bool found;
  final String? salesInvoice;
  final String? orderNumber;
  final String? customer;
  final String? customerName;
  final String? postingDate;
  final String? state;
  final String? posProfile;
  final int? docstatus;
  final bool belongsToChatCustomer;

  /// The number staff know the order by (Woo number when there is one).
  String get displayNumber => orderNumber ?? salesInvoice ?? '';

  factory ChatResolvedOrder.fromJson(dynamic json) {
    if (json is! Map) return const ChatResolvedOrder(found: false);
    final m = Map<String, dynamic>.from(json);
    return ChatResolvedOrder(
      found: _b(m['found']),
      salesInvoice: _s(m['sales_invoice']),
      orderNumber: _s(m['order_number']),
      customer: _s(m['customer']),
      customerName: _s(m['customer_name']),
      postingDate: _s(m['posting_date']),
      state: _s(m['state']),
      posProfile: _s(m['pos_profile']),
      docstatus: m['docstatus'] is num
          ? (m['docstatus'] as num).toInt()
          : int.tryParse(m['docstatus']?.toString() ?? ''),
      belongsToChatCustomer: !m.containsKey('belongs_to_chat_customer') ||
          _b(m['belongs_to_chat_customer']),
    );
  }
}

/// One order a receipt can be attached to (`get_receipt_targets`).
class ChatReceiptTarget {
  const ChatReceiptTarget({
    required this.salesInvoice,
    this.orderNumber,
    this.postingDate,
    this.state,
    this.paymentMethod,
    this.hasReceipt = false,
    this.receiptStatus,
    this.docstatus,
  });

  final String salesInvoice;
  final String? orderNumber;
  final String? postingDate;
  final String? state;
  final String? paymentMethod;
  final bool hasReceipt;
  final String? receiptStatus;
  final int? docstatus;

  String get displayNumber => orderNumber ?? salesInvoice;

  factory ChatReceiptTarget.fromJson(Map<String, dynamic> m) =>
      ChatReceiptTarget(
        salesInvoice: _s(m['sales_invoice']) ?? '',
        orderNumber: _s(m['order_number']),
        postingDate: _s(m['posting_date']),
        state: _s(m['state']),
        paymentMethod: _s(m['payment_method']),
        hasReceipt: _b(m['has_receipt']),
        receiptStatus: _s(m['receipt_status']),
        docstatus: m['docstatus'] is num ? (m['docstatus'] as num).toInt() : null,
      );

  static List<ChatReceiptTarget> listFrom(dynamic json) {
    dynamic rows = json;
    if (rows is Map) rows = rows['orders'] ?? rows['targets'] ?? rows['rows'];
    if (rows is! List) return const [];
    return [
      for (final r in rows)
        if (r is Map)
          ChatReceiptTarget.fromJson(Map<String, dynamic>.from(r)),
    ].where((t) => t.salesInvoice.isNotEmpty).toList();
  }
}

/// `attach_receipt_from_chat` answer.
class ChatAttachedReceipt {
  const ChatAttachedReceipt({
    required this.salesInvoice,
    this.receipt,
    this.paymentMethod,
    this.amount,
    this.status,
    this.receiptImageUrl,
  });

  final String salesInvoice;
  final String? receipt;
  final String? paymentMethod;
  final double? amount;
  final String? status;
  final String? receiptImageUrl;

  factory ChatAttachedReceipt.fromJson(dynamic json) {
    final m = json is Map ? Map<String, dynamic>.from(json) : <String, dynamic>{};
    return ChatAttachedReceipt(
      salesInvoice: _s(m['sales_invoice']) ?? '',
      receipt: _s(m['receipt']),
      paymentMethod: _s(m['payment_method']),
      amount: _d(m['amount']),
      status: _s(m['status']),
      receiptImageUrl: _s(m['receipt_image_url']),
    );
  }
}
