import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/fleet/data/fleet_repository.dart';
import 'package:jarz_pos/src/features/fleet/data/models/courier_tracking_models.dart';
import 'package:jarz_pos/src/features/fleet/data/models/fleet_models.dart';
import 'package:jarz_pos/src/features/fleet/presentation/widgets/courier_live_panels.dart';
import 'package:jarz_pos/src/features/fleet/presentation/widgets/courier_reorder_sheet.dart';
import 'package:jarz_pos/src/features/fleet/state/fleet_providers.dart';

final _now = DateTime(2026, 12, 18, 18, 0);

Map<String, dynamic> _order(String inv, [Map<String, dynamic>? extra]) => {
  'invoice': inv,
  'customer_name': 'Cust $inv',
  'address': '12 Abbas St',
  'lat': 30.06,
  'lng': 31.25,
  ...?extra,
};

CourierPosition _courier(
  List<Map<String, dynamic>> orders, {
  Object? routeSummary,
}) => CourierPosition.fromJson(
  {
    'party_type': 'Employee',
    'party': 'HR-EMP-5',
    'courier_name': 'Ahmed',
    'lat': 30.05,
    'lng': 31.24,
    'orders': orders,
    'route_summary': ?routeSummary,
  },
  branch: 'October',
  branchAsOf: _now,
  ttl: const Duration(minutes: 15),
  fetchedAt: _now,
);

/// Records every POST and answers with [handler]'s result.
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter([this.status = 200, this.body = '{"message":{}}']);

  final int status;
  final String body;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      body,
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

FleetRepository _repo(_RecordingAdapter adapter) {
  final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 400));
  dio.httpClientAdapter = adapter;
  return FleetRepository(dio);
}

void main() {
  group('model parsing', () {
    test('reads the new order and route_summary keys', () {
      final c = _courier(
        [
          _order('A', {
            'amount_to_collect': 350.5,
            'grand_total': 400,
            'payment_method': 'Cash',
            'slot_start': '2026-12-18T18:30:00',
            'slot_end': '2026-12-18T20:00:00',
            'delivery_sequence': 2,
            'manual': true,
            'display_id': '#9012',
          }),
        ],
        routeSummary: {
          'total_duration_s': 1200,
          'origin_source': 'branch',
          'manual_order': true,
          'to_collect': 350.5,
        },
      );
      final o = c.orders.single;
      expect(o.amountToCollect, 350.5);
      expect(o.grandTotal, 400);
      expect(o.paymentMethod, 'Cash');
      expect(o.slotStart, DateTime(2026, 12, 18, 18, 30));
      expect(o.slotEnd, DateTime(2026, 12, 18, 20));
      expect(o.deliverySequence, 2);
      expect(o.manual, isTrue);
      expect(o.displayId, '#9012');
      expect(o.shownId, '#9012');
      expect(o.isPaid, isFalse);
      final s = c.routeSummary!;
      expect(s.originSource, RouteOriginSource.branch);
      expect(s.manualOrder, isTrue);
      expect(s.toCollect, 350.5);
    });

    test('an older backend still parses (all keys absent)', () {
      final c = _courier([_order('A')], routeSummary: {'total_duration_s': 60});
      final o = c.orders.single;
      expect(o.amountToCollect, isNull);
      expect(o.hasAmount, isFalse);
      expect(o.hasSlot, isFalse);
      expect(o.manual, isFalse);
      expect(o.deliverySequence, 0);
      expect(o.shownId, 'A');
      final s = c.routeSummary!;
      expect(s.originSource, isNull);
      expect(s.manualOrder, isFalse);
      expect(s.toCollect, isNull);
    });

    test('zero amount means paid; live_fix and none origins parse', () {
      final o = _courier([
        _order('A', {'amount_to_collect': 0}),
      ]).orders.single;
      expect(o.isPaid, isTrue);
      expect(
        CourierRouteSummary.tryParse({'origin_source': 'live_fix'})!
            .originSource,
        RouteOriginSource.liveFix,
      );
      expect(
        CourierRouteSummary.tryParse({'origin_source': 'none'})!.originSource,
        RouteOriginSource.none,
      );
    });
  });

  group('repository request shape', () {
    test('set_courier_stop_order sends JSON-encoded invoices', () async {
      final adapter = _RecordingAdapter();
      await _repo(adapter).setCourierStopOrder(
        partyType: 'Employee',
        party: 'HR-EMP-5',
        invoices: const ['SINV-2', 'SINV-1'],
      );
      final req = adapter.requests.single;
      expect(
        req.path,
        '/api/method/jarz_pos.api.courier_routing.set_courier_stop_order',
      );
      expect(req.data, {
        'party_type': 'Employee',
        'party': 'HR-EMP-5',
        'invoices': jsonEncode(['SINV-2', 'SINV-1']),
      });
    });

    test('reset_courier_stop_order sends the courier only', () async {
      final adapter = _RecordingAdapter();
      await _repo(
        adapter,
      ).resetCourierStopOrder(partyType: 'Employee', party: 'HR-EMP-5');
      final req = adapter.requests.single;
      expect(
        req.path,
        '/api/method/jarz_pos.api.courier_routing.reset_courier_stop_order',
      );
      expect(req.data, {'party_type': 'Employee', 'party': 'HR-EMP-5'});
    });
  });

  group('detail panel', () {
    testWidgets('shows slot, cash, paid, manual, id and header', (t) async {
      t.view.physicalSize = const Size(420, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      var reorderTaps = 0;
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CourierDetailPanel(
              courier: _courier(
                [
                  _order('A', {
                    'route_position': 1,
                    'amount_to_collect': 350,
                    'slot_start': '2026-12-18T18:30:00',
                    'slot_end': '2026-12-18T20:00:00',
                    'manual': true,
                    'display_id': '#9012',
                  }),
                  _order('B', {'route_position': 2, 'amount_to_collect': 0}),
                ],
                routeSummary: {
                  'total_duration_s': 1200,
                  'finish_at': '2026-12-18T18:40:00',
                  'origin_source': 'branch',
                  'manual_order': true,
                  'to_collect': 350,
                },
              ),
              now: _now,
              route: null,
              onClose: () {},
              onReorder: () => reorderTaps++,
            ),
          ),
        ),
      );
      await t.pump();
      expect(find.text('6:30–8:00 PM'), findsOneWidget);
      expect(find.text('Collect 350 EGP'), findsOneWidget);
      expect(find.text('Paid'), findsOneWidget);
      expect(find.byKey(const ValueKey('order-manual-A')), findsOneWidget);
      expect(find.byKey(const ValueKey('order-manual-B')), findsNothing);
      expect(find.text('#9012'), findsOneWidget);
      expect(find.text('2 stops'), findsOneWidget);
      expect(find.text('To collect 350 EGP'), findsOneWidget);
      expect(find.text('from the branch'), findsOneWidget);
      expect(find.text('Manager order'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('courier-reorder-button')));
      expect(reorderTaps, 1);
    });

    testWidgets('no Reorder button without the callback', (t) async {
      await t.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CourierDetailPanel(
              courier: _courier([_order('A')]),
              now: _now,
              route: null,
              onClose: () {},
            ),
          ),
        ),
      );
      await t.pump();
      expect(find.byKey(const ValueKey('courier-reorder-button')), findsNothing);
    });
  });

  group('reorder sheet', () {
    Future<_RecordingAdapter> pumpSheet(
      WidgetTester t, {
      _RecordingAdapter? adapter,
      bool manual = false,
      List<CourierReorderResult?>? results,
    }) async {
      final a = adapter ?? _RecordingAdapter();
      final courier = _courier([
        _order('A', {'route_position': 1}),
        _order('B', {'route_position': 2}),
        _order('C', {'route_position': 3}),
      ]);
      await t.pumpWidget(
        ProviderScope(
          overrides: [fleetRepositoryProvider.overrideWithValue(_repo(a))],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    final r = await showModalBottomSheet<CourierReorderResult>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => CourierReorderSheet(
                        courier: courier,
                        orders: courier.ordersInRouteOrder,
                        manualOrder: manual,
                      ),
                    );
                    results?.add(r);
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      return a;
    }

    testWidgets('drag then save posts the new order', (t) async {
      final results = <CourierReorderResult?>[];
      final adapter = await pumpSheet(t, results: results);
      // Save is disabled until the order changes.
      expect(
        t.widget<FilledButton>(
          find.byKey(const ValueKey('courier-reorder-save')),
        ).onPressed,
        isNull,
      );
      // Drag A (first) below C (third).
      await t.drag(find.byIcon(Icons.drag_handle).first, const Offset(0, 220));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('courier-reorder-save')));
      await t.pumpAndSettle();
      final req = adapter.requests.single;
      final invoices =
          jsonDecode((req.data as Map)['invoices'] as String) as List;
      expect(invoices, ['B', 'C', 'A']);
      expect((req.data as Map)['party'], 'HR-EMP-5');
      expect(results, [CourierReorderResult.saved]);
    });

    testWidgets('back to automatic order calls reset', (t) async {
      final results = <CourierReorderResult?>[];
      final adapter = await pumpSheet(t, manual: true, results: results);
      await t.tap(find.byKey(const ValueKey('courier-reorder-reset')));
      await t.pumpAndSettle();
      expect(
        adapter.requests.single.path,
        endsWith('reset_courier_stop_order'),
      );
      expect(results, [CourierReorderResult.reset]);
    });

    testWidgets('a refusal shows the server text and keeps the sheet', (
      t,
    ) async {
      final adapter = await pumpSheet(
        t,
        adapter: _RecordingAdapter(
          417,
          jsonEncode({
            'message': 'Invoice A must be Out for Delivery with this courier.',
          }),
        ),
        manual: true,
      );
      await t.tap(find.byKey(const ValueKey('courier-reorder-reset')));
      await t.pumpAndSettle();
      expect(adapter.requests, hasLength(1));
      expect(find.byKey(const ValueKey('courier-reorder-error')), findsOneWidget);
      expect(find.textContaining('must be Out for Delivery'), findsOneWidget);
      expect(find.byType(CourierReorderSheet), findsOneWidget);
    });
  });

  group('poll pause', () {
    test('a paused controller does not read until released', () async {
      final repo = _CountingRepo();
      final controller = FleetController(
        repository: repo,
        pollInterval: const Duration(milliseconds: 10),
      );
      addTearDown(controller.dispose);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      controller.setPollPaused(true);
      final before = repo.calls;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(repo.calls, before);
      controller.setPollPaused(false);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(repo.calls, greaterThan(before));
    });
  });
}

class _CountingRepo extends FleetRepository {
  _CountingRepo() : super(Dio());
  int calls = 0;

  @override
  Future<FleetSnapshot> getLivePositions({String? branch}) async {
    calls++;
    return FleetSnapshot.fromJson({
      'success': true,
      'ttl_seconds': 900,
      'branches': const [],
    }, fetchedAt: DateTime(2026, 12, 18));
  }
}
