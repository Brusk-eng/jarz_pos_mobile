import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'dart:async';
import '../offline/offline_queue.dart';
import '../network/dio_provider.dart';
import '../constants/timing_config.dart';
import 'package:flutter/foundation.dart';

class OfflineSyncService {
  final OfflineQueue _offlineQueue;
  final Dio _dio;
  Timer? _syncTimer;
  bool _isSyncing = false;

  OfflineSyncService(this._offlineQueue, this._dio);

  void startPeriodicSync() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(PollingIntervals.offlineSync, (timer) {
      syncPendingTransactions();
    });
  }

  void stopPeriodicSync() {
    _syncTimer?.cancel();
  }

  Future<void> syncPendingTransactions() async {
    if (_isSyncing) return;
    _isSyncing = true;

    try {
      final pendingTransactions = await _offlineQueue.getPendingTransactions();
      
      if (pendingTransactions.isEmpty) {
        _isSyncing = false;
        return;
      }

      if (kDebugMode) {
        debugPrint('🔄 SYNC: Processing ${pendingTransactions.length} pending transactions');
      }

      for (final transaction in pendingTransactions) {
        await _processSingleTransaction(transaction);
      }

      // Clean up processed transactions
      await _offlineQueue.clearProcessed();
      
      if (kDebugMode) {
        debugPrint('✅ SYNC: Completed processing pending transactions');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('❌ SYNC: Error during sync: $e');
      }
    } finally {
      _isSyncing = false;
    }
  }

  /// The request body of a queued row.
  ///
  /// [OfflineQueue.addTransaction] stores the whole action
  /// (`{endpoint, method, data, headers}`) under the row's `data`, and rows
  /// written before the replay guard were wrapped once more on every failed
  /// replay. Peel every envelope layer off so the server gets the body the
  /// screen sent, never the envelope (2026-12: a purchase replay sent the
  /// envelope three layers deep, so `create_purchase_invoice` had no supplier).
  @visibleForTesting
  static dynamic replayBody(dynamic data) {
    var body = data;
    while (body is Map &&
        body.containsKey('endpoint') &&
        body.containsKey('method') &&
        body.containsKey('data')) {
      body = body['data'];
    }
    return body;
  }

  Future<void> _processSingleTransaction(Map<String, dynamic> transaction) async {
    final id = transaction['id'] as String;
    final endpoint = transaction['endpoint'] as String?;
    final method = transaction['method'] as String?;
    final data = replayBody(transaction['data']);

    if (endpoint == null || method == null) {
      await _offlineQueue.markAsError(id, 'Missing endpoint or method');
      return;
    }

    // Rows that are not a URL (e.g. `ofd_transition`) belong to the feature
    // that queued them and replays them itself; posting them here would 404
    // and park the action as an error.
    if (!endpoint.startsWith('/')) return;

    final options = Options(extra: const {kOfflineReplayExtra: true});

    try {
      Response response;

      switch (method.toUpperCase()) {
        case 'POST':
          response = await _dio.post(endpoint, data: data, options: options);
          break;
        case 'PUT':
          response = await _dio.put(endpoint, data: data, options: options);
          break;
        case 'PATCH':
          response = await _dio.patch(endpoint, data: data, options: options);
          break;
        default:
          await _offlineQueue.markAsError(id, 'Unsupported method: $method');
          return;
      }

      if (response.statusCode != null && response.statusCode! >= 200 && response.statusCode! < 300) {
        await _offlineQueue.markAsProcessed(id);
        if (kDebugMode) {
          debugPrint('✅ SYNC: Successfully processed transaction $id');
        }
      } else {
        await _offlineQueue.markAsError(id, 'HTTP ${response.statusCode}: ${response.statusMessage}');
      }
    } catch (e) {
      if (e is DioException) {
        // If it's a client error (4xx), don't retry
        if (e.response?.statusCode != null && e.response!.statusCode! >= 400 && e.response!.statusCode! < 500) {
          await _offlineQueue.markAsError(id, 'Client error: ${e.response?.statusCode} - ${e.message}');
        } else if (e.response != null) {
          // The server answered with an error (5xx): count it, so a request
          // the server can never accept is parked after
          // OfflineQueue.maxReplayAttempts instead of retried forever.
          await _offlineQueue.markAttemptFailed(
            id,
            'Server error: ${e.response?.statusCode} - ${e.message}',
          );
        } else {
          // Network error (still offline) - leave in queue for retry
          if (kDebugMode) {
            debugPrint('⏳ SYNC: Retrying transaction $id later due to: ${e.message}');
          }
        }
      } else {
        await _offlineQueue.markAsError(id, 'Unknown error: $e');
      }
    }
  }

  Future<int> getPendingCount() async {
    return await _offlineQueue.getPendingCount();
  }

  Future<void> forceSyncNow() async {
    await syncPendingTransactions();
  }

  void dispose() {
    stopPeriodicSync();
  }
}

final offlineSyncServiceProvider = Provider<OfflineSyncService>((ref) {
  final offlineQueue = ref.watch(offlineQueueProvider);
  final dio = ref.watch(dioProvider);
  final service = OfflineSyncService(offlineQueue, dio);
  
  // Start periodic sync
  service.startPeriodicSync();
  
  ref.onDispose(() => service.dispose());
  return service;
});
