import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android READ_CALL_LOG state. [unsupported] on web, iOS and desktop.
enum CallLogPermission { granted, denied, permanentlyDenied, unsupported }

enum DeviceCallType { outgoing, incoming, missed, rejected, other }

/// One row of the device call log.
class DeviceCall {
  final String id;
  final String number;
  final int dateMs;
  final int durationSeconds;
  final DeviceCallType type;

  const DeviceCall({
    required this.id,
    required this.number,
    required this.dateMs,
    required this.durationSeconds,
    required this.type,
  });

  factory DeviceCall.fromMap(Map<dynamic, dynamic> m) => DeviceCall(
        id: '${m['id'] ?? ''}',
        number: '${m['number'] ?? ''}',
        dateMs: (m['date'] as num?)?.toInt() ?? 0,
        durationSeconds: (m['duration'] as num?)?.toInt() ?? 0,
        type: switch ('${m['type']}') {
          'outgoing' => DeviceCallType.outgoing,
          'incoming' => DeviceCallType.incoming,
          'missed' => DeviceCallType.missed,
          'rejected' => DeviceCallType.rejected,
          _ => DeviceCallType.other,
        },
      );
}

abstract class CallLogService {
  bool get supported;
  Future<CallLogPermission> status();
  Future<bool> request();
  Future<bool> openSettings();
  Future<List<DeviceCall>> query(int sinceMillis);
}

/// Bridges to `CallLogChannel.kt`. Every method is a no-op off Android, and
/// never throws: a call-log failure must not get in the way of dialing.
class ChannelCallLogService implements CallLogService {
  static const MethodChannel _channel = MethodChannel('jarz/call_log');

  @override
  bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<CallLogPermission> status() async {
    if (!supported) return CallLogPermission.unsupported;
    try {
      final s = await _channel.invokeMethod<String>('status');
      return switch (s) {
        'granted' => CallLogPermission.granted,
        'permanently_denied' => CallLogPermission.permanentlyDenied,
        _ => CallLogPermission.denied,
      };
    } catch (e) {
      debugPrint('call_log status failed: $e');
      return CallLogPermission.denied;
    }
  }

  @override
  Future<bool> request() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('request') ?? false;
    } catch (e) {
      debugPrint('call_log request failed: $e');
      return false;
    }
  }

  @override
  Future<bool> openSettings() async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('openSettings') ?? false;
    } catch (e) {
      debugPrint('call_log openSettings failed: $e');
      return false;
    }
  }

  @override
  Future<List<DeviceCall>> query(int sinceMillis) async {
    if (!supported) return const [];
    try {
      final rows = await _channel
          .invokeListMethod<Map<dynamic, dynamic>>('query', {'sinceMillis': sinceMillis});
      return [for (final r in rows ?? const <Map<dynamic, dynamic>>[]) DeviceCall.fromMap(r)];
    } catch (e) {
      debugPrint('call_log query failed: $e');
      return const [];
    }
  }
}
