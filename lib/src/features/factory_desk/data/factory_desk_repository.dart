import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_endpoints.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/network/frappe_error_message.dart';
import '../models/desk_till_models.dart';

final factoryDeskRepositoryProvider = Provider<FactoryDeskRepository>((ref) {
  return FactoryDeskRepository(ref.watch(dioProvider));
});

/// HTTP access to `jarz_pos.api.factory_desk.*`: the Factory Desk till.
class FactoryDeskRepository {
  FactoryDeskRepository(this._dio);

  final Dio _dio;

  Future<DeskTillStatus> getTillStatus() async {
    final message = await _post(
      ApiEndpoints.getDeskTillStatus,
      const {},
      fallback: 'Could not read the Factory Desk till',
    );
    return message is Map
        ? DeskTillStatus.fromJson(Map<String, dynamic>.from(message))
        : const DeskTillStatus();
  }

  Future<List<DeskTillCount>> getTillCounts({int limit = 20}) async {
    final message = await _post(
      ApiEndpoints.getDeskTillCounts,
      {'limit': limit},
      fallback: 'Could not read the till counts',
    );
    return DeskTillCount.listFrom(message);
  }

  /// Records a count. The server posts the difference against Cash Over/Short
  /// (none when it is zero) and is idempotent on [clientRequestId], so a retry
  /// after a lost reply never books it twice.
  Future<void> recordTillCount({
    required double countedAmount,
    String? remarks,
    required String clientRequestId,
  }) async {
    await _post(
      ApiEndpoints.recordDeskTillCount,
      {
        'counted_amount': countedAmount,
        if (remarks != null && remarks.trim().isNotEmpty)
          'remarks': remarks.trim(),
        'client_request_id': clientRequestId,
      },
      fallback: 'Could not record the till count',
    );
  }

  /// Frappe wraps a whitelisted method's return in `{"message": ...}`. A
  /// refusal is thrown with the server's own sentence.
  Future<dynamic> _post(
    String endpoint,
    Map<String, dynamic> body, {
    required String fallback,
  }) async {
    try {
      final response = await _dio.post(endpoint, data: body);
      final payload = response.data;
      if (payload is Map && payload.containsKey('message')) {
        return payload['message'];
      }
      return payload;
    } catch (e) {
      throw Exception(extractFrappeErrorMessage(e, fallback: fallback));
    }
  }
}
