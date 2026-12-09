import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/l10n/app_localizations.dart';
import 'package:jarz_pos/src/features/courier_alerts/data/courier_alert_models.dart';
import 'package:jarz_pos/src/features/courier_alerts/data/courier_alerts_repository.dart';
import 'package:jarz_pos/src/features/courier_alerts/presentation/courier_alert_location_labels.dart';
import 'package:jarz_pos/src/features/courier_alerts/presentation/courier_alert_sheet.dart';
import 'package:jarz_pos/src/features/geo/presentation/widgets/location_preview_map.dart';

import '../../helpers/fake_tile_provider.dart';

class _FakeRepo extends CourierAlertsRepository {
  _FakeRepo({this.failWith}) : super(Dio());

  final Object? failWith;
  final applied = <String>[];

  @override
  Future<void> applyLocation({required String name, String? note}) async {
    if (failWith != null) throw failWith!;
    applied.add(name);
  }
}

final _en = CourierAlertLocationLabels.forLanguage('en');

Map<String, dynamic> _json({Map<String, dynamic> extra = const {}}) => {
  'name': 'CA-9',
  'anomaly_type': 'Customer Location Differs',
  'severity': 'Medium',
  'status': 'Open',
  'invoice': 'SINV-1',
  'latitude': 30.05,
  'longitude': 31.25,
  'address': 'Ali - Maadi',
  'observed': 420.4,
  'unit': 'm',
  'pin_latitude': 30.046,
  'pin_longitude': 31.25,
  'pin_source': 'pos_link',
  'can_apply_location': true,
  ...extra,
};

Future<_FakeRepo> _pump(
  WidgetTester tester,
  CourierAlert alert, {
  _FakeRepo? repo,
  List<bool?>? results,
}) async {
  final fake = repo ?? _FakeRepo();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        courierAlertsRepositoryProvider.overrideWithValue(fake),
        locationTileProviderProvider.overrideWithValue(FakeTileProvider()),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final r = await showCourierAlertSheet(context, alert);
                results?.add(r);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return fake;
}

void main() {
  group('CourierAlert parsing', () {
    test('reads the location fields', () {
      final a = CourierAlert.fromJson(_json());
      expect(a.canApplyLocation, isTrue);
      expect(a.latitude, 30.05);
      expect(a.pinSource, 'pos_link');
      expect(a.address, 'Ali - Maadi');
      expect(a.hasSpot, isTrue);
      expect(a.hasPin, isTrue);
      expect(a.distanceMeters, 420.4);
    });

    test('is defensive when the fields are missing or oddly typed', () {
      final a = CourierAlert.fromJson({
        'name': 'CA-1',
        'latitude': 'abc',
        'longitude': null,
        'can_apply_location': 'garbage',
      });
      expect(a.canApplyLocation, isFalse);
      expect(a.hasSpot, isFalse);
      expect(a.distanceMeters, isNull);
      expect(
        CourierAlert.fromJson({
          'name': 'x',
          'can_apply_location': 1,
          'latitude': '30.1',
          'longitude': '31.2',
        }).canApplyLocation,
        isTrue,
      );
    });

    test('computes the distance when the server sent none', () {
      final a = CourierAlert.fromJson(_json(extra: {'observed': null}));
      expect(a.distanceMeters, closeTo(445, 15));
    });

    test('the new type is known', () {
      expect(knownCourierAnomalyTypes, contains('Customer Location Differs'));
    });
  });

  testWidgets('shows the map card and applies after confirming', (
    tester,
  ) async {
    final results = <bool?>[];
    final repo = await _pump(
      tester,
      CourierAlert.fromJson(_json()),
      results: results,
    );

    expect(find.text(_en.typeName), findsOneWidget);
    expect(find.text(_en.useAsNewLocation), findsOneWidget);
    expect(find.textContaining('420 m apart'), findsOneWidget);
    expect(find.textContaining('Pasted map link'), findsOneWidget);

    await tester.tap(find.text(_en.useAsNewLocation));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ali - Maadi'), findsOneWidget);
    await tester.tap(find.text(_en.confirmAction));
    await tester.pumpAndSettle();

    expect(repo.applied, ['CA-9']);
    expect(results, [true]);
  });

  testWidgets('cancelling the confirmation calls nothing', (tester) async {
    final repo = await _pump(tester, CourierAlert.fromJson(_json()));
    await tester.tap(find.text(_en.useAsNewLocation));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.cancel));
    await tester.pumpAndSettle();
    expect(repo.applied, isEmpty);
  });

  testWidgets('shows the server refusal as-is', (tester) async {
    await _pump(
      tester,
      CourierAlert.fromJson(_json()),
      repo: _FakeRepo(
        failWith: DioException(
          requestOptions: RequestOptions(path: '/x'),
          response: Response(
            requestOptions: RequestOptions(path: '/x'),
            statusCode: 417,
            data: {
              'exc_type': 'ValidationError',
              '_server_messages':
                  '["{\\"message\\": \\"Only a line manager can do this\\"}"]',
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text(_en.useAsNewLocation));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.confirmAction));
    await tester.pumpAndSettle();
    expect(find.textContaining('Only a line manager'), findsOneWidget);
  });

  testWidgets('no card without can_apply_location', (tester) async {
    await _pump(
      tester,
      CourierAlert.fromJson(_json(extra: {'can_apply_location': false})),
    );
    expect(find.text(_en.useAsNewLocation), findsNothing);
  });
}
