import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

const _kDeviceKey = 'jarz_staff_device_id';

/// The install's UUID, generated once and kept in secure storage (web:
/// shared_preferences, which is localStorage). Sent as `X-Jarz-Device`.
class StaffDevice {
  StaffDevice._();
  static String? _cached;

  static Future<String> id() async {
    final c = _cached;
    if (c != null) return c;
    String? v;
    try {
      const s = FlutterSecureStorage(
        aOptions: AndroidOptions(encryptedSharedPreferences: true),
      );
      v = await s.read(key: _kDeviceKey);
      if (v == null || v.isEmpty) {
        v = const Uuid().v4();
        await s.write(key: _kDeviceKey, value: v);
      }
    } catch (_) {
      try {
        final p = await SharedPreferences.getInstance();
        v = p.getString(_kDeviceKey);
        if (v == null || v.isEmpty) {
          v = const Uuid().v4();
          await p.setString(_kDeviceKey, v);
        }
      } catch (_) {
        v = const Uuid().v4();
      }
    }
    return _cached = v;
  }

  static void resetForTest() => _cached = null;
}

final staffDeviceIdProvider = FutureProvider<String>((ref) => StaffDevice.id());
