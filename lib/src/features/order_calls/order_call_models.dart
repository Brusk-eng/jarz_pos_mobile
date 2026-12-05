import '../../core/utils/order_display_id.dart';

/// Call state of one invoice, as the backend reports it.
class OrderCallStatus {
  final int callCount;
  final int answeredCallCount;
  final DateTime? lastCallAt;
  final bool lastCallAnswered;

  const OrderCallStatus({
    this.callCount = 0,
    this.answeredCallCount = 0,
    this.lastCallAt,
    this.lastCallAnswered = false,
  });

  static const none = OrderCallStatus();

  bool get hasCalls => callCount > 0;
  bool get hasAnswered => answeredCallCount > 0;

  factory OrderCallStatus.fromJson(Map<String, dynamic> json) => OrderCallStatus(
        callCount: _asInt(json['call_count']),
        answeredCallCount: _asInt(json['answered_call_count']),
        lastCallAt: DateTime.tryParse('${json['last_call_at'] ?? ''}'),
        lastCallAnswered: json['last_call_answered'] == true ||
            json['last_call_answered'] == 1,
      );
}

int _asInt(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;

/// One row of `get_order_calls`.
class OrderCallEntry {
  final String name;
  final String phone;
  final String direction;
  final DateTime? startedAt;
  final int? durationSeconds;
  final bool answered;
  final String source;
  final String? loggedBy;
  final String? loggedByName;
  final bool beforeDispatch;

  const OrderCallEntry({
    required this.name,
    required this.phone,
    required this.direction,
    this.startedAt,
    this.durationSeconds,
    this.answered = false,
    this.source = '',
    this.loggedBy,
    this.loggedByName,
    this.beforeDispatch = false,
  });

  factory OrderCallEntry.fromJson(Map<String, dynamic> j) => OrderCallEntry(
        name: '${j['name'] ?? ''}',
        phone: '${j['phone'] ?? ''}',
        direction: '${j['direction'] ?? ''}',
        startedAt: DateTime.tryParse('${j['started_at'] ?? ''}'),
        durationSeconds: j['duration_seconds'] is num
            ? (j['duration_seconds'] as num).toInt()
            : null,
        answered: j['answered'] == true || j['answered'] == 1,
        source: '${j['source'] ?? ''}',
        loggedBy: j['logged_by']?.toString(),
        loggedByName: j['logged_by_name']?.toString(),
        beforeDispatch: j['before_dispatch'] == true || j['before_dispatch'] == 1,
      );
}

/// Result of `log_order_calls`.
class LogCallsResult {
  final int logged;
  final int duplicates;
  final List<Map<String, dynamic>> rejected;
  final Map<String, OrderCallStatus> invoices;

  const LogCallsResult({
    this.logged = 0,
    this.duplicates = 0,
    this.rejected = const [],
    this.invoices = const {},
  });

  factory LogCallsResult.fromJson(Map<String, dynamic> j) {
    final inv = <String, OrderCallStatus>{};
    final raw = j['invoices'];
    if (raw is Map) {
      raw.forEach((k, v) {
        if (v is Map) inv['$k'] = OrderCallStatus.fromJson(Map<String, dynamic>.from(v));
      });
    }
    return LogCallsResult(
      logged: _asInt(j['logged']),
      duplicates: _asInt(j['duplicates']),
      rejected: [
        for (final r in (j['rejected'] as List? ?? const []))
          if (r is Map) Map<String, dynamic>.from(r),
      ],
      invoices: inv,
    );
  }
}

class ComplianceTotals {
  final int dispatched;
  final int called;
  final int reached;
  final double calledPct;
  final double reachedPct;

  const ComplianceTotals({
    this.dispatched = 0,
    this.called = 0,
    this.reached = 0,
    this.calledPct = 0,
    this.reachedPct = 0,
  });

  factory ComplianceTotals.fromJson(Map<String, dynamic> j) => ComplianceTotals(
        dispatched: _asInt(j['dispatched']),
        called: _asInt(j['called']),
        reached: _asInt(j['reached']),
        calledPct: _asDouble(j['called_pct']),
        reachedPct: _asDouble(j['reached_pct']),
      );
}

double _asDouble(dynamic v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

class ComplianceBranch {
  final String posProfile;
  final ComplianceTotals totals;
  const ComplianceBranch(this.posProfile, this.totals);
}

class ComplianceUser {
  final String user;
  final String fullName;
  final int calls;
  final int answered;
  const ComplianceUser(this.user, this.fullName, this.calls, this.answered);
}

class UncalledOrder {
  final String invoice;

  /// WooCommerce order number, when the backend sends one (older servers do
  /// not). Staff see this, never the invoice name.
  final int? wooOrderId;
  final String posProfile;
  final String customer;
  final String customerName;
  final DateTime? dispatchedAt;
  final int callsTotal;
  const UncalledOrder({
    required this.invoice,
    this.wooOrderId,
    required this.posProfile,
    required this.customer,
    required this.customerName,
    this.dispatchedAt,
    this.callsTotal = 0,
  });

  String get displayId => orderDisplayId(invoice, wooOrderId: wooOrderId);
}

class CallCompliance {
  final String fromDate;
  final String toDate;
  final List<ComplianceBranch> branches;
  final ComplianceTotals totals;
  final List<ComplianceUser> byUser;
  final List<UncalledOrder> uncalled;

  const CallCompliance({
    required this.fromDate,
    required this.toDate,
    this.branches = const [],
    this.totals = const ComplianceTotals(),
    this.byUser = const [],
    this.uncalled = const [],
  });

  factory CallCompliance.fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> rows(String k) => [
          for (final r in (j[k] as List? ?? const []))
            if (r is Map) Map<String, dynamic>.from(r),
        ];
    return CallCompliance(
      fromDate: '${j['from_date'] ?? ''}',
      toDate: '${j['to_date'] ?? ''}',
      totals: ComplianceTotals.fromJson(
          Map<String, dynamic>.from((j['totals'] as Map?) ?? const {})),
      branches: [
        for (final b in rows('branches'))
          ComplianceBranch('${b['pos_profile'] ?? ''}', ComplianceTotals.fromJson(b)),
      ],
      byUser: [
        for (final u in rows('by_user'))
          ComplianceUser('${u['user'] ?? ''}', '${u['full_name'] ?? ''}',
              _asInt(u['calls']), _asInt(u['answered'])),
      ],
      uncalled: [
        for (final u in rows('uncalled'))
          UncalledOrder(
            invoice: '${u['invoice'] ?? ''}',
            wooOrderId: normalizeWooOrderId(u['woo_order_id']),
            posProfile: '${u['pos_profile'] ?? ''}',
            customer: '${u['customer'] ?? ''}',
            customerName: '${u['customer_name'] ?? ''}',
            dispatchedAt: DateTime.tryParse('${u['dispatched_at'] ?? ''}'),
            callsTotal: _asInt(u['calls_total']),
          ),
      ],
    );
  }
}

/// One row of `get_device_calls`.
class DeviceCallRow {
  final String callUid;
  final DateTime? startedAt;
  final String phone;
  final String direction;
  final int durationSeconds;
  final bool answered;
  final String source;
  final String? loggedBy;
  final String? loggedByName;
  final String? posProfile;
  final List<String> invoices;

  /// Invoice name -> WooCommerce number, for the invoices that have one.
  final Map<String, int> wooOrderIds;
  final String customerName;

  const DeviceCallRow({
    required this.callUid,
    this.startedAt,
    required this.phone,
    required this.direction,
    this.durationSeconds = 0,
    this.answered = false,
    this.source = '',
    this.loggedBy,
    this.loggedByName,
    this.posProfile,
    this.invoices = const [],
    this.wooOrderIds = const {},
    this.customerName = '',
  });

  factory DeviceCallRow.fromJson(Map<String, dynamic> j) => DeviceCallRow(
        callUid: '${j['call_uid'] ?? ''}',
        startedAt: DateTime.tryParse('${j['started_at'] ?? ''}'),
        phone: '${j['phone'] ?? ''}',
        direction: '${j['direction'] ?? ''}',
        durationSeconds: _asInt(j['duration_seconds']),
        answered: j['answered'] == true || j['answered'] == 1,
        source: '${j['source'] ?? ''}',
        loggedBy: j['logged_by']?.toString(),
        loggedByName: j['logged_by_name']?.toString(),
        posProfile: j['pos_profile']?.toString(),
        invoices: [
          for (final i in (j['invoices'] as List? ?? const [])) '$i',
        ],
        wooOrderIds: _wooIdMap(j['woo_order_ids']),
        customerName: '${j['customer_name'] ?? ''}',
      );

  /// What a person should read for [invoice] in this call row.
  String displayFor(String invoice) =>
      orderDisplayId(invoice, wooOrderId: wooOrderIds[invoice]);
}

/// Tolerant parse of an `{invoice: woo_order_id}` map; absent or malformed
/// input gives an empty map.
Map<String, int> _wooIdMap(dynamic v) {
  if (v is! Map) return const {};
  final out = <String, int>{};
  v.forEach((k, val) {
    final id = normalizeWooOrderId(val);
    if (id != null) out['$k'] = id;
  });
  return out;
}

class DeviceCallTotals {
  final int calls;
  final int outgoing;
  final int incoming;
  final int answered;
  final int unmatched;
  final int talkSeconds;

  const DeviceCallTotals({
    this.calls = 0,
    this.outgoing = 0,
    this.incoming = 0,
    this.answered = 0,
    this.unmatched = 0,
    this.talkSeconds = 0,
  });

  factory DeviceCallTotals.fromJson(Map<String, dynamic> j) => DeviceCallTotals(
        calls: _asInt(j['calls']),
        outgoing: _asInt(j['outgoing']),
        incoming: _asInt(j['incoming']),
        answered: _asInt(j['answered']),
        unmatched: _asInt(j['unmatched']),
        talkSeconds: _asInt(j['talk_seconds']),
      );
}

class DeviceCallUser {
  final String user;
  final String fullName;
  final DeviceCallTotals totals;
  const DeviceCallUser(this.user, this.fullName, this.totals);
}

class DeviceCalls {
  final List<DeviceCallRow> calls;
  final DeviceCallTotals totals;
  final List<DeviceCallUser> byUser;

  const DeviceCalls({
    this.calls = const [],
    this.totals = const DeviceCallTotals(),
    this.byUser = const [],
  });

  factory DeviceCalls.fromJson(Map<String, dynamic> j) => DeviceCalls(
        calls: [
          for (final c in (j['calls'] as List? ?? const []))
            if (c is Map) DeviceCallRow.fromJson(Map<String, dynamic>.from(c)),
        ],
        totals: DeviceCallTotals.fromJson(
            Map<String, dynamic>.from((j['totals'] as Map?) ?? const {})),
        byUser: [
          for (final u in (j['by_user'] as List? ?? const []))
            if (u is Map)
              DeviceCallUser('${u['user'] ?? ''}', '${u['full_name'] ?? ''}',
                  DeviceCallTotals.fromJson(Map<String, dynamic>.from(u))),
        ],
      );
}

/// One phone in `get_call_devices`.
class CallDevice {
  final String deviceId;
  final String user;
  final String fullName;
  final String? posProfile;
  final String permission;
  final bool tracking;
  final DateTime? lastSeen;
  final DateTime? lastSyncAt;
  final DateTime? lastCallAt;
  final int callsSeen48h;
  final int uploads48h;
  final String status; // ok | permission_off | not_syncing | no_calls | stale | not_tracked

  const CallDevice({
    required this.deviceId,
    required this.user,
    this.fullName = '',
    this.posProfile,
    this.permission = '',
    this.tracking = false,
    this.lastSeen,
    this.lastSyncAt,
    this.lastCallAt,
    this.callsSeen48h = 0,
    this.uploads48h = 0,
    this.status = '',
  });

  factory CallDevice.fromJson(Map<String, dynamic> j) => CallDevice(
        deviceId: '${j['device_id'] ?? ''}',
        user: '${j['user'] ?? ''}',
        fullName: '${j['full_name'] ?? ''}',
        posProfile: j['pos_profile']?.toString(),
        permission: '${j['permission'] ?? ''}',
        tracking: j['tracking'] == true || j['tracking'] == 1,
        lastSeen: DateTime.tryParse('${j['last_seen'] ?? ''}'),
        lastSyncAt: DateTime.tryParse('${j['last_sync_at'] ?? ''}'),
        lastCallAt: DateTime.tryParse('${j['last_call_at'] ?? ''}'),
        callsSeen48h: _asInt(j['calls_seen_48h']),
        uploads48h: _asInt(j['uploads_48h']),
        status: '${j['status'] ?? ''}',
      );
}

class SilentLogin {
  final String user;
  final String fullName;
  final String branches;
  final DateTime? lastActive;
  const SilentLogin(this.user, this.fullName, this.branches, this.lastActive);
}

class CallDevices {
  final List<CallDevice> devices;
  final List<SilentLogin> silentLogins;
  const CallDevices({this.devices = const [], this.silentLogins = const []});

  factory CallDevices.fromJson(Map<String, dynamic> j) => CallDevices(
        devices: [
          for (final d in (j['devices'] as List? ?? const []))
            if (d is Map) CallDevice.fromJson(Map<String, dynamic>.from(d)),
        ],
        silentLogins: [
          for (final s in (j['silent_logins'] as List? ?? const []))
            if (s is Map)
              SilentLogin(
                '${s['user'] ?? ''}',
                '${s['full_name'] ?? ''}',
                s['branches'] is List
                    ? (s['branches'] as List).join(', ')
                    : '${s['branches'] ?? ''}',
                DateTime.tryParse('${s['last_active'] ?? ''}'),
              ),
        ],
      );
}
