import 'dart:math' as math;

/// Result of `get_checkin_state`.
class CheckinState {
  CheckinState({
    required this.enabled,
    required this.geolocationRequired,
    required this.nextLogType,
    required this.canCheckoutAnywhere,
    required this.mayCheckinAnyBranch,
    this.last,
    this.shift,
    this.serverTime,
    this.message,
  });

  final bool enabled;
  final bool geolocationRequired;
  final String nextLogType; // IN | OUT
  final bool canCheckoutAnywhere;
  final bool mayCheckinAnyBranch;
  final LastPunch? last;
  final TodayShift? shift;
  final DateTime? serverTime;
  final String? message;

  bool get isIn => nextLogType == 'IN';

  factory CheckinState.fromJson(Map<String, dynamic> j) {
    final last = j['last'];
    final shift = j['today_shift'];
    return CheckinState(
      enabled: j['checkin_enabled'] != false,
      geolocationRequired: j['geolocation_required'] != false,
      nextLogType: '${j['next_log_type']}' == 'OUT' ? 'OUT' : 'IN',
      canCheckoutAnywhere: j['can_checkout_anywhere'] == true,
      mayCheckinAnyBranch: j['may_checkin_any_branch'] == true,
      last: last is Map ? LastPunch.fromJson(Map<String, dynamic>.from(last)) : null,
      shift: shift is Map ? TodayShift.fromJson(Map<String, dynamic>.from(shift)) : null,
      serverTime: parseServerTime('${j['server_time'] ?? ''}'),
      message: j['message']?.toString(),
    );
  }
}

class LastPunch {
  LastPunch({required this.logType, this.time, this.deviceFlag, this.remote = false});
  final String logType;
  final DateTime? time;
  final String? deviceFlag;
  final bool remote;

  factory LastPunch.fromJson(Map<String, dynamic> j) => LastPunch(
    logType: '${j['log_type']}',
    time: parseServerTime('${j['time'] ?? ''}'),
    deviceFlag: j['device_flag']?.toString(),
    remote: j['remote'] == true || j['remote'] == 1,
  );
}

class TodayShift {
  TodayShift({
    this.shiftType,
    this.start,
    this.end,
    this.branch,
    this.locationName,
    this.latitude,
    this.longitude,
    this.radius,
  });
  final String? shiftType;
  final String? start;
  final String? end;
  final String? branch;
  final String? locationName;
  final double? latitude;
  final double? longitude;
  final double? radius;

  bool get hasLocation => latitude != null && longitude != null;
  String get placeName => (locationName?.isNotEmpty ?? false)
      ? locationName!
      : (branch ?? '');

  factory TodayShift.fromJson(Map<String, dynamic> j) => TodayShift(
    shiftType: j['shift_type']?.toString(),
    start: j['start']?.toString(),
    end: j['end']?.toString(),
    branch: j['branch']?.toString(),
    locationName: j['location_name']?.toString(),
    latitude: _d(j['latitude']),
    longitude: _d(j['longitude']),
    radius: _d(j['radius']),
  );
}

double? _d(Object? v) {
  if (v == null) return null;
  if (v is num) return v == 0 ? null : v.toDouble();
  final p = double.tryParse('$v');
  return (p == null || p == 0) ? null : p;
}

/// `2026-12-05 08:03:11` or ISO; returns null if unreadable.
DateTime? parseServerTime(String s) {
  final t = s.trim();
  if (t.isEmpty) return null;
  return DateTime.tryParse(t.replaceFirst(' ', 'T'));
}

String formatClientTime(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} '
      '${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

/// Great-circle distance in metres.
double distanceMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

/// Outcome of a `check` call.
class CheckResult {
  CheckResult({
    required this.ok,
    this.code,
    this.message,
    this.distanceM,
    this.branch,
    this.recordedLogType,
    this.remote = false,
    this.clockSkewS,
  });
  final bool ok;
  final String? code;
  final String? message;
  final double? distanceM;
  final String? branch;
  final String? recordedLogType;
  final bool remote;
  final num? clockSkewS;

  factory CheckResult.fromJson(Map<String, dynamic> j) {
    final c = j['checkin'];
    final cm = c is Map ? c : const {};
    return CheckResult(
      ok: j['ok'] == true,
      code: j['code']?.toString(),
      message: j['message']?.toString(),
      distanceM: _num(j['distance_m'] ?? cm['distance_m']),
      branch: j['branch']?.toString(),
      recordedLogType: cm['log_type']?.toString(),
      remote: cm['remote'] == true || cm['remote'] == 1,
      clockSkewS: j['clock_skew_s'] is num ? j['clock_skew_s'] as num : null,
    );
  }
}

double? _num(Object? v) => v is num ? v.toDouble() : double.tryParse('$v');
