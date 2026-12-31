import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/network/frappe_error_message.dart';

/// Endpoints kept here (not in `ApiEndpoints`) on purpose: a change under
/// `core/` forces a full APK release instead of a Shorebird patch.
const String getFactoryOrderHoldsPath =
    '/api/method/jarz_pos.api.replenishment.get_factory_order_holds';
const String setFactoryOrderHoldPath =
    '/api/method/jarz_pos.api.replenishment.set_factory_order_hold';

/// One flavour of a booked factory order.
class FactoryHoldLine {
  const FactoryHoldLine({
    required this.itemCode,
    required this.itemName,
    required this.qty,
    required this.atFactory,
    required this.keepQty,
  });

  factory FactoryHoldLine.fromJson(Map<String, dynamic> json) =>
      FactoryHoldLine(
        itemCode: '${json['item_code'] ?? ''}',
        itemName: '${json['item_name'] ?? json['item_code'] ?? ''}',
        qty: _num(json['qty']),
        atFactory: _num(json['at_factory']),
        // Anything unclear reads as kept: never offer a customer's jars.
        keepQty: json['keep_qty'] is num
            ? _num(json['keep_qty'])
            : (json['keep'] != false && json['keep'] != 0
                  ? _num(json['qty'])
                  : 0),
      );

  final String itemCode;
  final String itemName;
  final double qty;
  final double atFactory;

  /// Jars the order holds at the factory, out of [qty]. It can be more than the
  /// factory has: a fully held order also claims the jars still to be made.
  final double keepQty;
}

/// What one line shows: [kept] of at most [max] jars standing in the factory,
/// and [toBranches], what is left of the flavour after every waiting order.
class FactoryHoldSplit {
  const FactoryHoldSplit(this.kept, this.max, this.toBranches);

  final double kept;
  final double max;
  final double toBranches;
}

String factoryHoldKey(FactoryHoldOrder order, FactoryHoldLine line) =>
    '${order.invoice}|${line.itemCode}';

/// Shares the jars standing in the factory between [orders], first delivery
/// first, with the unsaved choices in [edits] (by [factoryHoldKey]) applied.
Map<String, FactoryHoldSplit> splitFactoryHolds(
  List<FactoryHoldOrder> orders, [
  Map<String, double> edits = const {},
]) {
  final left = <String, double>{};
  final kept = <String, (double, double)>{};
  for (final order in orders) {
    for (final line in order.lines) {
      final key = factoryHoldKey(order, line);
      final available = left[line.itemCode] ?? line.atFactory;
      final max = math.min(line.qty, available);
      final keep = math.min(edits[key] ?? line.keepQty, max);
      kept[key] = (keep, max);
      left[line.itemCode] = available - keep;
    }
  }
  return {
    for (final order in orders)
      for (final line in order.lines)
        factoryHoldKey(order, line): FactoryHoldSplit(
          kept[factoryHoldKey(order, line)]!.$1,
          kept[factoryHoldKey(order, line)]!.$2,
          left[line.itemCode]!,
        ),
  };
}

/// A booked order that ships from the factory and has not left yet.
class FactoryHoldOrder {
  const FactoryHoldOrder({
    required this.invoice,
    required this.orderRef,
    required this.customer,
    required this.deliveryDate,
    required this.lines,
  });

  factory FactoryHoldOrder.fromJson(Map<String, dynamic> json) =>
      FactoryHoldOrder(
        invoice: '${json['invoice'] ?? ''}',
        orderRef: '${json['order_ref'] ?? json['invoice'] ?? ''}',
        customer: '${json['customer'] ?? ''}',
        deliveryDate: DateTime.tryParse('${json['delivery_date'] ?? ''}'),
        lines: [
          for (final line in (json['lines'] as List? ?? const []))
            if (line is Map)
              FactoryHoldLine.fromJson(Map<String, dynamic>.from(line)),
        ],
      );

  final String invoice;
  final String orderRef;
  final String customer;
  final DateTime? deliveryDate;
  final List<FactoryHoldLine> lines;
}

double _num(Object? v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

final factoryOrderHoldsServiceProvider = Provider<FactoryOrderHoldsService>(
  (ref) => FactoryOrderHoldsService(ref.watch(dioProvider)),
);

class FactoryOrderHoldsService {
  FactoryOrderHoldsService(this._dio);

  final Dio _dio;

  Future<List<FactoryHoldOrder>> getOrders() async {
    try {
      return _orders((await _dio.get(getFactoryOrderHoldsPath)).data);
    } catch (error) {
      throw mapFrappeError(error, fallback: 'Failed to load factory orders');
    }
  }

  /// [keepQty] null holds the whole line, jars still to be made included.
  Future<List<FactoryHoldOrder>> setKeep({
    required String invoice,
    required String itemCode,
    required double? keepQty,
  }) async {
    try {
      final resp = await _dio.post(
        setFactoryOrderHoldPath,
        data: {
          'invoice': invoice,
          'item_code': itemCode,
          'keep': keepQty == null ? 1 : 0,
          if (keepQty != null) 'keep_qty': keepQty,
        },
      );
      return _orders(resp.data);
    } catch (error) {
      throw mapFrappeError(error, fallback: 'Failed to save the choice');
    }
  }

  List<FactoryHoldOrder> _orders(Object? payload) {
    final message = payload is Map && payload['message'] is Map
        ? payload['message'] as Map
        : (payload is Map ? payload : const {});
    return [
      for (final order in (message['orders'] as List? ?? const []))
        if (order is Map)
          FactoryHoldOrder.fromJson(Map<String, dynamic>.from(order)),
    ];
  }
}
