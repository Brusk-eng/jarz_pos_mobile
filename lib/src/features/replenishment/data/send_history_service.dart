import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/network/frappe_error_message.dart';
import 'models/send_history.dart';

/// Endpoint kept here (not in `ApiEndpoints`) on purpose: a change under
/// `core/` forces a full APK release instead of a Shorebird patch.
const String getSendHistoryPath =
    '/api/method/jarz_pos.api.replenishment.get_send_history';

final sendHistoryServiceProvider = Provider<SendHistoryService>((ref) {
  return SendHistoryService(ref.watch(dioProvider));
});

/// What was sent from [warehouse] over the last [days] days.
final sendHistoryProvider = FutureProvider.autoDispose
    .family<SendHistory, ({String warehouse, int days})>((ref, args) {
      return ref
          .watch(sendHistoryServiceProvider)
          .getSendHistory(sourceWarehouse: args.warehouse, days: args.days);
    });

class SendHistoryService {
  SendHistoryService(this._dio);

  final Dio _dio;

  Future<SendHistory> getSendHistory({
    required String sourceWarehouse,
    int days = 14,
  }) async {
    try {
      final resp = await _dio.get(
        getSendHistoryPath,
        queryParameters: {'source_warehouse': sourceWarehouse, 'days': days},
      );
      final payload = resp.data;
      final message = (payload is Map && payload['message'] is Map)
          ? Map<String, dynamic>.from(payload['message'] as Map)
          : (payload is Map
                ? Map<String, dynamic>.from(payload)
                : <String, dynamic>{});
      return SendHistory.fromJson(message);
    } catch (error) {
      throw mapFrappeError(error, fallback: 'Failed to load the send history');
    }
  }
}
