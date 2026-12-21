import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/network/dio_provider.dart';
import 'package:jarz_pos/src/core/offline/offline_queue.dart';
import 'package:jarz_pos/src/core/sync/offline_sync_service.dart';

class _Adapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  int status = 200;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({'message': 'ok'}),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _purchase = '/api/method/jarz_pos.api.purchase.create_purchase_invoice';
const _body = {'supplier': 'S1', 'items': [], 'idempotency_key': 'pi-1'};

Map<String, dynamic> _envelope(Object? data) => {
      'endpoint': _purchase,
      'method': 'POST',
      'data': data,
      'headers': {'X-Jarz-Platform': 'web'},
    };

void main() {
  group('replayBody', () {
    test('peels the envelope the queue stores', () {
      expect(OfflineSyncService.replayBody(_envelope(_body)), _body);
    });

    test('peels envelopes nested by earlier failed replays', () {
      final nested = _envelope(_envelope(_envelope(_body)));
      expect(OfflineSyncService.replayBody(nested), _body);
    });

    test('leaves a plain body alone', () {
      expect(OfflineSyncService.replayBody(_body), _body);
      expect(OfflineSyncService.replayBody(null), isNull);
    });
  });

  group('shouldQueueForOfflineReplay', () {
    test('a create POST is queued', () {
      expect(
        shouldQueueForOfflineReplay(RequestOptions(path: _purchase, method: 'POST')),
        isTrue,
      );
    });

    test('a replay is never queued again', () {
      expect(
        shouldQueueForOfflineReplay(RequestOptions(
          path: _purchase,
          method: 'POST',
          extra: {kOfflineReplayExtra: true},
        )),
        isFalse,
      );
    });
  });

  group('syncPendingTransactions', () {
    late OfflineQueue queue;
    late _Adapter adapter;
    late OfflineSyncService service;

    setUp(() {
      queue = OfflineQueue.memoryOnly();
      adapter = _Adapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..httpClientAdapter = adapter;
      service = OfflineSyncService(queue, dio);
    });

    test('posts the real body, flagged as a replay', () async {
      // What the queue held on production: the envelope wrapped twice more.
      await queue.addTransaction(_envelope(_envelope(_body)));

      await service.syncPendingTransactions();

      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.single.path, _purchase);
      expect(adapter.requests.single.data, _body);
      expect(adapter.requests.single.extra[kOfflineReplayExtra], isTrue);
      expect(await queue.getPendingCount(), 0);
    });

    test('leaves feature-owned rows (not a URL) for their owner', () async {
      await queue.addTransaction({
        'endpoint': 'ofd_transition',
        'method': 'POST',
        'data': {'invoice_id': 'INV-1'},
      });

      await service.syncPendingTransactions();

      expect(adapter.requests, isEmpty);
      expect(await queue.getPendingCount(), 1);
    });

    test('a server error is parked after the retry cap, not retried forever',
        () async {
      adapter.status = 500;
      await queue.addTransaction(_envelope(_body));

      for (var i = 0; i < OfflineQueue.maxReplayAttempts; i++) {
        await service.syncPendingTransactions();
      }

      expect(adapter.requests, hasLength(OfflineQueue.maxReplayAttempts));
      expect(await queue.getPendingCount(), 0);
      expect(await queue.getFailedTransactions(), hasLength(1));
    });
  });
}
