import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Small persisted state for call tracking.
abstract class OrderCallStore {
  Future<int?> lastSyncMs();
  Future<void> setLastSyncMs(int ms);
  Future<String> deviceId();
  Future<bool> permissionAsked();
  Future<void> setPermissionAsked();
}

class PrefsOrderCallStore implements OrderCallStore {
  static const _kLastSync = 'order_calls.last_sync_ms';
  static const _kDeviceId = 'order_calls.device_id';
  static const _kAsked = 'order_calls.permission_asked';

  @override
  Future<int?> lastSyncMs() async =>
      (await SharedPreferences.getInstance()).getInt(_kLastSync);

  @override
  Future<void> setLastSyncMs(int ms) async =>
      (await SharedPreferences.getInstance()).setInt(_kLastSync, ms);

  @override
  Future<String> deviceId() async {
    final p = await SharedPreferences.getInstance();
    var id = p.getString(_kDeviceId);
    if (id == null || id.isEmpty) {
      final r = Random.secure();
      String hex(int n) =>
          List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join();
      id = '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
      await p.setString(_kDeviceId, id);
    }
    return id;
  }

  @override
  Future<bool> permissionAsked() async =>
      (await SharedPreferences.getInstance()).getBool(_kAsked) ?? false;

  @override
  Future<void> setPermissionAsked() async =>
      (await SharedPreferences.getInstance()).setBool(_kAsked, true);
}
