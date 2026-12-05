import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:jarz_pos/src/staff/core/api/staff_api.dart';

typedef FakeHandler = Map<String, dynamic> Function(
    String method, Map<String, dynamic>? args);

/// Records every call; [handler] decides the reply (or throws).
class FakeStaffApi extends StaffApi {
  FakeStaffApi(this.handler);
  final FakeHandler handler;
  final calls = <({String method, Map<String, dynamic>? args})>[];

  @override
  Future<Map<String, dynamic>> get(String method,
      [Map<String, dynamic>? params]) async {
    calls.add((method: method, args: params));
    return handler(method, params);
  }

  @override
  Future<Map<String, dynamic>> post(String method,
      [Map<String, dynamic>? body]) async {
    calls.add((method: method, args: body));
    return handler(method, body);
  }

  Iterable<({String method, Map<String, dynamic>? args})> callsTo(String m) =>
      calls.where((c) => c.method.endsWith(m));
}

Widget staffTestApp(FakeStaffApi api, Widget home,
    {List<Override> overrides = const []}) {
  return ProviderScope(
    overrides: [staffApiProvider.overrideWithValue(api), ...overrides],
    child: MaterialApp(locale: const Locale('en'), home: home),
  );
}
