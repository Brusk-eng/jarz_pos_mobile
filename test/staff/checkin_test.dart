import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/staff/core/api/staff_api.dart';
import 'package:jarz_pos/src/staff/features/checkin/checkin_card.dart';
import 'package:jarz_pos/src/staff/features/checkin/checkin_messages.dart';
import 'package:jarz_pos/src/staff/features/checkin/checkin_models.dart';
import 'package:jarz_pos/src/staff/features/checkin/staff_location.dart';

class FakeApi extends StaffApi {
  FakeApi(this.state, this.checkReply);
  Map<String, dynamic> state;
  Map<String, dynamic> checkReply;
  final calls = <String, Map<String, dynamic>?>{};

  @override
  Future<Map<String, dynamic>> get(String m, [Map<String, dynamic>? p]) async {
    calls[m] = p;
    return state;
  }

  @override
  Future<Map<String, dynamic>> post(String m, [Map<String, dynamic>? b]) async {
    calls[m] = b;
    return checkReply;
  }
}

class FakeLoc implements StaffLocationService {
  FakeLoc(this.result);
  LocationResult result;
  @override
  Future<LocationResult> current() async => result;
  @override
  Future<void> openSettings(LocationFailure why) async {}
}

Map<String, dynamic> stateJson({String next = 'IN', bool anywhere = false}) => {
  'ok': true,
  'checkin_enabled': true,
  'geolocation_required': true,
  'next_log_type': next,
  'can_checkout_anywhere': anywhere,
  'may_checkin_any_branch': false,
  'last': {'log_type': 'OUT', 'time': '2026-12-04 22:00:00', 'remote': false},
  'today_shift': {
    'shift_type': 'Morning',
    'start': '09:00:00',
    'end': '17:00:00',
    'branch': 'Nasr City',
    'location_name': 'Nasr City',
    'latitude': 30.05,
    'longitude': 31.33,
    'radius': 200,
  },
  'server_time': DateTime.now().toIso8601String(),
};

Widget host(FakeApi api, LocationResult loc, {bool ar = false}) => ProviderScope(
  overrides: [
    staffApiProvider.overrideWithValue(api),
    staffLocationServiceProvider.overrideWithValue(FakeLoc(loc)),
    staffMapEnabledProvider.overrideWithValue(false),
  ],
  child: MaterialApp(
    locale: Locale(ar ? 'ar' : 'en'),
    supportedLocales: const [Locale('ar'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: const Scaffold(body: StaffCheckinCard()),
  ),
);

void main() {
  test('error codes map to Arabic and English, server text kept for OTHER', () {
    for (final c in [
      'NO_EMPLOYEE', 'CHECKIN_DISABLED', 'NO_LOCATION', 'NOT_ROSTERED',
      'DAY_OFF', 'OUT_OF_RANGE', 'TOO_SOON', 'CLOCK_SKEW',
    ]) {
      final m = checkinErrorMessage(c, distanceM: 350);
      expect(m.en.isNotEmpty && m.ar.isNotEmpty && m.en != m.ar, true, reason: c);
    }
    expect(checkinErrorMessage('OUT_OF_RANGE', distanceM: 350, branch: 'X').ar, contains('350'));
    expect(checkinErrorMessage('OTHER', serverMessage: 'Boom').en, 'Boom');
    expect(checkinErrorMessage('OTHER', serverMessage: 'Boom').ar, 'Boom');
  });

  test('distance is roughly right', () {
    expect(distanceMeters(30.05, 31.33, 30.05, 31.33), 0);
    final d = distanceMeters(30.05, 31.33, 30.051, 31.33);
    expect(d, closeTo(111, 3));
  });

  testWidgets('card shows shift, last punch and Check in', (t) async {
    final api = FakeApi(stateJson(), {});
    await t.pumpWidget(host(api, const LocationResult.fail(LocationFailure.denied)));
    await t.pumpAndSettle();
    expect(find.text('09:00 - 17:00'), findsOneWidget);
    expect(find.text('Check in'), findsOneWidget);
    expect(find.textContaining('Last: check-out'), findsOneWidget);
  });

  testWidgets('card Arabic RTL label', (t) async {
    await t.pumpWidget(host(FakeApi(stateJson(next: 'OUT'), {}),
        const LocationResult.fail(LocationFailure.denied), ar: true));
    await t.pumpAndSettle();
    expect(find.text('تسجيل انصراف'), findsOneWidget);
  });

  testWidgets('denied location blocks confirm', (t) async {
    final api = FakeApi(stateJson(), {});
    await t.pumpWidget(host(api, const LocationResult.fail(LocationFailure.denied)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('staff_checkin_button')));
    await t.pumpAndSettle();
    expect(find.textContaining('Location permission is needed'), findsOneWidget);
    expect(find.text('Confirm check in'), findsNothing);
    expect(api.calls.containsKey('jarz_pos.api.staff_checkin.check'), false);
  });

  testWidgets('successful punch sends coords and shows result', (t) async {
    final api = FakeApi(stateJson(), {
      'ok': true,
      'checkin': {'log_type': 'IN', 'time': '2026-12-05 09:01:00', 'distance_m': 40},
    });
    await t.pumpWidget(host(api, const LocationResult.ok(StaffPosition(30.0501, 31.3301, 12))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('staff_checkin_button')));
    await t.pumpAndSettle();
    expect(find.textContaining('Distance to branch'), findsOneWidget);
    await t.tap(find.text('Confirm check in'));
    await t.pumpAndSettle();
    expect(find.text('Checked in'), findsOneWidget);
    final sent = api.calls['jarz_pos.api.staff_checkin.check']!;
    expect(sent['log_type'], 'IN');
    expect(sent['latitude'], 30.0501);
    expect(sent['accuracy'], 12);
    expect(sent['client_time'], isA<String>());
  });

  testWidgets('OUT stored as IN is explained', (t) async {
    final api = FakeApi(stateJson(next: 'OUT'), {
      'ok': true,
      'checkin': {'log_type': 'IN', 'time': '2026-12-05 09:01:00'},
    });
    await t.pumpWidget(host(api, const LocationResult.ok(StaffPosition(30.0501, 31.3301, 12))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('staff_checkin_button')));
    await t.pumpAndSettle();
    await t.tap(find.text('Confirm check out'));
    await t.pumpAndSettle();
    expect(find.textContaining('recorded as a check in'), findsOneWidget);
  });

  testWidgets('OUT_OF_RANGE shows mapped message with distance', (t) async {
    final api = FakeApi(stateJson(), {
      'ok': false, 'code': 'OUT_OF_RANGE', 'message': 'You must be within 200 meters', 'distance_m': 480,
    });
    await t.pumpWidget(host(api, const LocationResult.ok(StaffPosition(30.06, 31.34, 10))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('staff_checkin_button')));
    await t.pumpAndSettle();
    await t.tap(find.text('Confirm check in'));
    await t.pumpAndSettle();
    expect(find.textContaining('too far from Nasr City (480 m)'), findsOneWidget);
  });

  testWidgets('remote check-out is called out for can_checkout_anywhere', (t) async {
    final api = FakeApi(stateJson(next: 'OUT', anywhere: true), {});
    await t.pumpWidget(host(api, const LocationResult.ok(StaffPosition(30.1, 31.4, 10))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('staff_checkin_button')));
    await t.pumpAndSettle();
    expect(find.textContaining('remote check-out'), findsOneWidget);
    expect(find.text('Confirm remote check out'), findsOneWidget);
  });

  testWidgets('network failure keeps nothing recorded', (t) async {
    final api = _ThrowApi(stateJson());
    await t.pumpWidget(host(api, const LocationResult.ok(StaffPosition(30.0501, 31.3301, 12))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('staff_checkin_button')));
    await t.pumpAndSettle();
    await t.tap(find.text('Confirm check in'));
    await t.pumpAndSettle();
    expect(find.textContaining('No connection'), findsOneWidget);
  });
}

class _ThrowApi extends FakeApi {
  _ThrowApi(Map<String, dynamic> s) : super(s, {});
  @override
  Future<Map<String, dynamic>> post(String m, [Map<String, dynamic>? b]) async =>
      throw StaffApiException('NETWORK', 'down');
}
