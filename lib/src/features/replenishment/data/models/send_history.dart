// What was sent to the branches from the "Send to branches" screen. Hand
// written (no build_runner): parsed defensively because the numbers arrive as
// ints or doubles and most fields can be null.

enum SendStatus { pending, received, rejected, cancelled, direct }

SendStatus _statusOf(Object? raw) {
  switch ('${raw ?? ''}'.trim().toLowerCase()) {
    case 'received':
      return SendStatus.received;
    case 'rejected':
      return SendStatus.rejected;
    case 'cancelled':
    case 'canceled':
      return SendStatus.cancelled;
    case 'direct':
      return SendStatus.direct;
    default:
      return SendStatus.pending;
  }
}

String _str(Object? v) => v == null ? '' : '$v'.trim();

String? _strOrNull(Object? v) {
  final s = _str(v);
  return s.isEmpty ? null : s;
}

double _num(Object? v) {
  if (v is num) return v.toDouble();
  return double.tryParse(_str(v)) ?? 0;
}

double? _numOrNull(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(_str(v));
}

DateTime? _date(Object? v) {
  final s = _str(v);
  return s.isEmpty ? null : DateTime.tryParse(s.replaceFirst(' ', 'T'));
}

class SendHistoryItem {
  const SendHistoryItem({
    required this.itemCode,
    required this.itemName,
    required this.sentQty,
    this.receivedQty,
  });

  final String itemCode;
  final String itemName;
  final double sentQty;

  /// Null until the branch confirmed (or for a direct transfer).
  final double? receivedQty;

  /// The branch counted a different quantity than was sent.
  bool get differs => receivedQty != null && receivedQty != sentQty;

  factory SendHistoryItem.fromJson(Map<String, dynamic> json) {
    final code = _str(json['item_code']);
    final name = _str(json['item_name']);
    return SendHistoryItem(
      itemCode: code,
      itemName: name.isEmpty ? code : name,
      sentQty: _num(json['sent_qty']),
      receivedQty: _numOrNull(json['received_qty']),
    );
  }
}

class SendRecord {
  const SendRecord({
    required this.name,
    required this.kind,
    required this.status,
    required this.toWarehouse,
    required this.branchLabel,
    required this.sentAt,
    required this.sentBy,
    required this.closedAt,
    required this.closedBy,
    required this.rejectReason,
    required this.wasChanged,
    required this.totalSent,
    required this.totalReceived,
    required this.cartons,
    required this.large,
    required this.b2b,
    required this.items,
  });

  final String name;

  /// `handover` or `direct`.
  final String kind;
  final SendStatus status;
  final String toWarehouse;
  final String branchLabel;
  final DateTime? sentAt;

  /// Full name when the server sent one, else the user id.
  final String sentBy;
  final DateTime? closedAt;
  final String closedBy;
  final String? rejectReason;
  final bool wasChanged;
  final double totalSent;
  final double? totalReceived;
  final int cartons;
  final int large;
  final int b2b;
  final List<SendHistoryItem> items;

  /// Branch name to show: the label, falling back to the warehouse.
  String get branch => branchLabel.isNotEmpty ? branchLabel : toWarehouse;

  /// Jars that really left: a cancelled or rejected send moved nothing.
  bool get counts =>
      status != SendStatus.cancelled && status != SendStatus.rejected;

  factory SendRecord.fromJson(Map<String, dynamic> json) {
    final items = json['items'];
    final sentName = _str(json['sent_by_name']);
    final closedName = _str(json['closed_by_name']);
    return SendRecord(
      name: _str(json['name']),
      kind: _str(json['kind']).isEmpty ? 'handover' : _str(json['kind']),
      status: _statusOf(json['status']),
      toWarehouse: _str(json['to_warehouse']),
      branchLabel: _str(json['branch_label']),
      sentAt: _date(json['sent_at']),
      sentBy: sentName.isNotEmpty ? sentName : _str(json['sent_by']),
      closedAt: _date(json['closed_at']),
      closedBy: closedName.isNotEmpty ? closedName : _str(json['closed_by']),
      rejectReason: _strOrNull(json['reject_reason']),
      wasChanged: json['was_changed'] == true || json['was_changed'] == 1,
      totalSent: _num(json['total_sent']),
      totalReceived: _numOrNull(json['total_received']),
      cartons: _num(json['cartons']).round(),
      large: _num(json['large']).round(),
      b2b: _num(json['b2b']).round(),
      items: [
        if (items is List)
          for (final i in items)
            if (i is Map)
              SendHistoryItem.fromJson(Map<String, dynamic>.from(i)),
      ],
    );
  }
}

class SendHistory {
  const SendHistory({
    required this.sourceWarehouse,
    required this.days,
    required this.sends,
  });

  final String sourceWarehouse;
  final int days;
  final List<SendRecord> sends;

  factory SendHistory.fromJson(Map<String, dynamic> json) {
    final sends = json['sends'];
    return SendHistory(
      sourceWarehouse: _str(json['source_warehouse']),
      days: _num(json['days']).round(),
      sends: [
        if (sends is List)
          for (final s in sends)
            if (s is Map) SendRecord.fromJson(Map<String, dynamic>.from(s)),
      ],
    );
  }
}
