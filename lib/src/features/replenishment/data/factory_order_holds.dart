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
    required this.keep,
  });

  factory FactoryHoldLine.fromJson(Map<String, dynamic> json) =>
      FactoryHoldLine(
        itemCode: '${json['item_code'] ?? ''}',
        itemName: '${json['item_name'] ?? json['item_code'] ?? ''}',
        qty: _num(json['qty']),
        atFactory: _num(json['at_factory']),
        // Anything unclear reads as kept: never offer a customer's jars.
        keep: json['keep'] != false && json['keep'] != 0,
      );

  final String itemCode;
  final String itemName;
  final double qty;
  final double atFactory;

  /// True: the jars wait at the factory for the order. False: the branches may
  /// have them now and the order takes the next batch.
  final bool keep;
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

  Future<List<FactoryHoldOrder>> setKeep({
    required String invoice,
    required String itemCode,
    required bool keep,
  }) async {
    try {
      final resp = await _dio.post(
        setFactoryOrderHoldPath,
        data: {
          'invoice': invoice,
          'item_code': itemCode,
          'keep': keep ? 1 : 0,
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
