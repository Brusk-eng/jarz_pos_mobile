import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/features/replenishment/data/models/send_history.dart';
import 'package:jarz_pos/src/features/replenishment/data/send_history_service.dart';
import 'package:jarz_pos/src/features/replenishment/domain/send_history_days.dart';

import '../../../helpers/mock_services.dart';

Map<String, dynamic> _send(String name, String? at, {Object? total = 10}) => {
  'name': name,
  'kind': 'handover',
  'status': 'received',
  'to_warehouse': null,
  'branch_label': null,
  'sent_at': at,
  'sent_by': 'u@x',
  'sent_by_name': null,
  'closed_at': null,
  'was_changed': 1,
  'total_sent': total,
  'total_received': null,
  'cartons': null,
  'items': [
    {'item_code': 'A', 'item_name': null, 'sent_qty': 15, 'received_qty': 14.0},
    {
      'item_code': 'B',
      'item_name': 'Bee',
      'sent_qty': 2.5,
      'received_qty': null,
    },
  ],
};

void main() {
  test('parses nulls and ints defensively', () {
    final r = SendRecord.fromJson(_send('H1', '2026-12-03T22:48:59'));
    expect(r.branch, '');
    expect(r.sentBy, 'u@x');
    expect(r.totalSent, 10.0);
    expect(r.totalReceived, isNull);
    expect(r.cartons, 0);
    expect(r.wasChanged, isTrue);
    expect(r.sentAt, DateTime(2026, 12, 3, 22, 48, 59));
    expect(r.items[0].itemName, 'A');
    expect(r.items[0].differs, isTrue);
    expect(r.items[1].differs, isFalse);
  });

  test('qty formatting', () {
    expect(formatQty(145.0), '145');
    expect(formatQty(2.5), '2.5');
  });

  test('groups by day, newest first; cancelled jars not counted', () {
    final a = SendRecord.fromJson(_send('A', '2026-12-03T10:00:00', total: 5));
    final b = SendRecord.fromJson(_send('B', '2026-12-03T12:00:00', total: 7));
    final c = SendRecord.fromJson({
      ..._send('C', '2026-12-02T09:00:00', total: 9),
      'status': 'cancelled',
    });
    final days = groupSendsByDay([a, c, b]);
    expect(days.length, 2);
    expect(days[0].sends.map((s) => s.name), ['B', 'A']);
    expect(days[0].jars, 12);
    expect(days[1].jars, 0);
    expect(branchesIn([a, b, c]), isEmpty);
    expect(daysAgo(DateTime(2026, 12, 3), DateTime(2026, 12, 4)), 1);
    expect(daysAgo(DateTime(2026, 11, 3), DateTime(2026, 12, 4)), isNull);
  });

  test('service unwraps message and sends the query', () async {
    final dio = MockDio();
    dio.setResponse(
      getSendHistoryPath,
      createSuccessResponse(
        data: {
          'source_warehouse': 'FG - J',
          'days': 7,
          'sends': [_send('H1', '2026-12-03T22:48:59')],
        },
      ),
    );
    final h = await SendHistoryService(
      dio,
    ).getSendHistory(sourceWarehouse: 'FG - J', days: 7);
    expect(h.days, 7);
    expect(h.sends.single.name, 'H1');
  });
}
