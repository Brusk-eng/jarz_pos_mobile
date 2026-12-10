// `get_customer_orders`: the linked customer's past orders, shown in the chat
// thread so staff can read them and start the same order again.
//
// Same defensive parsing as chat_models.dart: every reader tolerates a missing
// or oddly-typed value instead of throwing. Wire values (state, status,
// payment method) stay as the server sends them.

import 'chat_models.dart';

Map<String, dynamic> _map(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return const <String, dynamic>{};
}

/// One flavour inside a bundle line; [qty] is per bundle.
class ChatPastOrderChild {
  final String itemCode;
  final String itemName;
  final double qty;

  const ChatPastOrderChild({
    required this.itemCode,
    this.itemName = '',
    this.qty = 1,
  });

  factory ChatPastOrderChild.fromJson(dynamic raw) {
    final json = _map(raw);
    final code = chatString(json['item_code']).trim();
    return ChatPastOrderChild(
      itemCode: code,
      itemName: chatNullableString(json['item_name']) ?? code,
      qty: chatDouble(json['qty'], fallback: 1),
    );
  }
}

/// One line of a past order: a plain item, or a bundle with its flavours.
class ChatPastOrderLine {
  static const kindItem = 'item';
  static const kindBundle = 'bundle';

  final String kind;
  final String itemCode;
  final String itemName;

  /// Number of items, or of bundles for a bundle line.
  final double qty;
  final double amount;
  final String? bundleCode;

  /// A free promo line.
  final bool free;
  final List<ChatPastOrderChild> children;

  const ChatPastOrderLine({
    this.kind = kindItem,
    this.itemCode = '',
    this.itemName = '',
    this.qty = 1,
    this.amount = 0,
    this.bundleCode,
    this.free = false,
    this.children = const <ChatPastOrderChild>[],
  });

  bool get isBundle =>
      kind == kindBundle || bundleCode != null || children.isNotEmpty;

  factory ChatPastOrderLine.fromJson(dynamic raw) {
    final json = _map(raw);
    final code = chatString(json['item_code']).trim();
    final rawChildren = json['children'];
    final children = rawChildren is List
        ? rawChildren
            .whereType<Map>()
            .map(ChatPastOrderChild.fromJson)
            .where((c) => c.itemCode.isNotEmpty || c.itemName.isNotEmpty)
            .toList(growable: false)
        : const <ChatPastOrderChild>[];
    final bundleCode = chatNullableString(json['bundle_code']);
    final kind = chatNullableString(json['kind'])?.toLowerCase() ??
        (bundleCode != null || children.isNotEmpty ? kindBundle : kindItem);
    return ChatPastOrderLine(
      kind: kind,
      itemCode: code,
      itemName: chatNullableString(json['item_name']) ?? code,
      qty: chatDouble(json['qty'], fallback: 1),
      amount: chatDouble(json['amount']),
      bundleCode: bundleCode,
      free: chatBool(json['free']),
      children: children,
    );
  }
}

/// One past order (a Sales Invoice) of the linked customer.
class ChatPastOrder {
  /// The Sales Invoice name: what "Order again" sends back.
  final String name;

  /// The WooCommerce order number, the id customers and staff know.
  final int? wooOrderId;
  final String? postingDate;
  final String? postingTime;

  /// The board state label ("Delivered", "Out For Delivery"...).
  final String? state;

  /// The ERPNext status ("Paid", "Unpaid", "Return"...).
  final String? status;
  final double grandTotal;
  final String? paymentMethod;
  final bool isPickup;
  final String? territory;
  final String? address;
  final String? deliveryDate;
  final String? deliverySlotLabel;
  final String? courier;
  final String? courierPhone;

  /// "Returned" / "Partially Returned", or null.
  final String? returnStatus;
  final bool canReorder;
  final List<ChatPastOrderLine> lines;

  const ChatPastOrder({
    required this.name,
    this.wooOrderId,
    this.postingDate,
    this.postingTime,
    this.state,
    this.status,
    this.grandTotal = 0,
    this.paymentMethod,
    this.isPickup = false,
    this.territory,
    this.address,
    this.deliveryDate,
    this.deliverySlotLabel,
    this.courier,
    this.courierPhone,
    this.returnStatus,
    this.canReorder = true,
    this.lines = const <ChatPastOrderLine>[],
  });

  /// "21001" (the Woo number) when there is one, else the invoice name.
  String get displayNumber => wooOrderId?.toString() ?? name;

  /// The posting date (and time, when sent) as local wall-clock time.
  DateTime? get postedAt {
    final date = postingDate?.trim() ?? '';
    if (date.isEmpty) return null;
    final time = postingTime?.trim() ?? '';
    if (time.isNotEmpty) {
      // Frappe can send "18:20:11.123456"; drop the fraction.
      final clean = time.split('.').first;
      final parsed = DateTime.tryParse('$date $clean');
      if (parsed != null) return parsed;
    }
    return DateTime.tryParse(date);
  }

  bool get isReturned => returnStatus != null;

  /// A short one-line summary of the lines ("2× Nutella Jar, Trio Box").
  String get linesSummary => lines
      .map((l) => l.qty == 1 ? l.itemName : '${chatQtyLabel(l.qty)}× ${l.itemName}')
      .join(', ');

  factory ChatPastOrder.fromJson(dynamic raw) {
    final json = _map(raw);
    final rawLines = json['lines'];
    final woo = chatInt(json['woo_order_id']);
    return ChatPastOrder(
      name: chatString(json['name']).trim(),
      wooOrderId: woo > 0 ? woo : null,
      postingDate: chatNullableString(json['posting_date']),
      postingTime: chatNullableString(json['posting_time']),
      state: chatNullableString(json['state']),
      status: chatNullableString(json['status']),
      grandTotal: chatDouble(json['grand_total']),
      paymentMethod: chatNullableString(json['payment_method']),
      isPickup: chatBool(json['is_pickup']),
      territory: chatNullableString(json['territory']),
      address: chatNullableString(json['address']),
      deliveryDate: chatNullableString(json['delivery_date']),
      deliverySlotLabel: chatNullableString(json['delivery_slot_label']),
      courier: chatNullableString(json['courier']),
      courierPhone: chatNullableString(json['courier_phone']),
      returnStatus: chatNullableString(json['return_status']),
      // Absent on an older server: let the server decide on the reorder call.
      canReorder: json.containsKey('can_reorder')
          ? chatBool(json['can_reorder'])
          : true,
      lines: rawLines is List
          ? rawLines
              .whereType<Map>()
              .map(ChatPastOrderLine.fromJson)
              .where((l) => l.itemCode.isNotEmpty || l.itemName.isNotEmpty)
              .toList(growable: false)
          : const <ChatPastOrderLine>[],
    );
  }
}

/// `get_customer_orders` answer.
class ChatCustomerOrders {
  /// The linked customer, or null when the chat has none.
  final String? customer;

  /// Newest first.
  final List<ChatPastOrder> orders;

  const ChatCustomerOrders({
    this.customer,
    this.orders = const <ChatPastOrder>[],
  });

  factory ChatCustomerOrders.fromJson(dynamic raw) {
    final json = _map(raw);
    final rawOrders = json['orders'];
    final orders = rawOrders is List
        ? rawOrders
            .whereType<Map>()
            .map(ChatPastOrder.fromJson)
            .where((o) => o.name.isNotEmpty)
            .toList()
        : <ChatPastOrder>[];
    // Newest first, whatever order the server used.
    final indexed = orders.asMap().entries.toList()
      ..sort((a, b) {
        final ta = a.value.postedAt;
        final tb = b.value.postedAt;
        if (ta != null && tb != null && ta != tb) return tb.compareTo(ta);
        return a.key.compareTo(b.key);
      });
    return ChatCustomerOrders(
      customer: chatNullableString(json['customer']),
      orders: List.unmodifiable(indexed.map((e) => e.value)),
    );
  }
}

/// "2" for 2.0, "1.5" for 1.5.
String chatQtyLabel(double qty) {
  if (qty == qty.roundToDouble()) return qty.toInt().toString();
  return qty
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}
