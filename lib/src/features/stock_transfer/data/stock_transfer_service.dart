import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/constants/api_endpoints.dart';
import 'stock_handover_models.dart';

/// The tester's side switch, read by every stock-handover call. Lives here
/// (not under `state/`) so the service provider can watch it without an
/// import cycle; `state/stock_handover_providers.dart` re-exports it.
///
/// In memory only: an app restart is back to [HandoverSwitchOption.manager].
final handoverActAsProvider =
    NotifierProvider<HandoverActAsNotifier, HandoverSwitchOption>(
  HandoverActAsNotifier.new,
);

class HandoverActAsNotifier extends Notifier<HandoverSwitchOption> {
  @override
  HandoverSwitchOption build() => HandoverSwitchOption.manager;

  void select(HandoverSwitchOption option) {
    final next = option.isSwitched ? option : HandoverSwitchOption.manager;
    if (next == state && next.label == state.label) return;
    state = next;
  }

  void reset() => select(HandoverSwitchOption.manager);
}

final stockTransferServiceProvider = Provider<StockTransferService>((ref) {
  final dio = ref.watch(dioProvider);
  final actAs = ref.watch(handoverActAsProvider.select((o) => o.key));
  return StockTransferService(dio, actAs: actAs);
});

class StockTransferService {
  final Dio _dio;

  /// Default `act_as` for every stock-handover call (`manager` / null = no
  /// switch). A per-call `actAs` overrides it.
  final String? actAs;

  StockTransferService(this._dio, {this.actAs});

  /// The `act_as` a call sends, or null to send nothing (no switch), so an
  /// older server sees exactly the request it always did.
  String? effectiveActAs([String? override]) {
    final value = (override ?? actAs)?.trim();
    if (value == null || value.isEmpty || value == kHandoverActAsManager) {
      return null;
    }
    return value;
  }

  /// `pos_profile` + `act_as` for one stock-handover call. Under a side
  /// switch `pos_profile` is left out: the server then uses the switched
  /// branch's own profile, rather than the tester's selected one (which may
  /// belong to another branch).
  Map<String, dynamic> _handoverScope({String? posProfile, String? actAs}) {
    final switched = effectiveActAs(actAs);
    return {
      if (switched == null && posProfile != null && posProfile.isNotEmpty)
        'pos_profile': posProfile,
      if (switched != null) 'act_as': switched,
    };
  }

  Future<List<Map<String, dynamic>>> listPosProfiles() async {
    final resp = await _dio.post(ApiEndpoints.transferListPosProfiles, data: {});
    final payload = resp.data;
    if (payload is Map && payload['message'] is List) return (payload['message'] as List).cast<Map<String, dynamic>>();
    if (payload is List) return payload.cast<Map<String, dynamic>>();
    return [];
  }

  Future<List<Map<String, dynamic>>> listItemGroups({String? search}) async {
    final resp = await _dio.post(ApiEndpoints.transferListItemGroups, data: { if (search != null) 'search': search });
    final payload = resp.data;
    if (payload is Map && payload['message'] is List) return (payload['message'] as List).cast<Map<String, dynamic>>();
    if (payload is List) return payload.cast<Map<String, dynamic>>();
    return [];
  }

  Future<List<Map<String, dynamic>>> searchItemsWithStock({
    required String sourceWarehouse,
    required String targetWarehouse,
    String? search,
    String? itemGroup,
  }) async {
    final resp = await _dio.post(ApiEndpoints.searchItemsWithStock, data: {
      'source_warehouse': sourceWarehouse,
      'target_warehouse': targetWarehouse,
      if (search != null) 'search': search,
      if (itemGroup != null) 'item_group': itemGroup,
    });
    final payload = resp.data;
    if (payload is Map && payload['message'] is List) return (payload['message'] as List).cast<Map<String, dynamic>>();
    if (payload is List) return payload.cast<Map<String, dynamic>>();
    return [];
  }

  /// Past Material Transfer entries, newest first.
  ///
  /// Returns `(transfers, total)`; `total` is the count matching the filters,
  /// which is what the caller pages against.
  Future<({List<Map<String, dynamic>> transfers, int total})> listTransfers({
    int limit = 30,
    int page = 0,
    String? sourceWarehouse,
    String? targetWarehouse,
    String? fromDate,
    String? toDate,
    String? search,
  }) async {
    final resp = await _dio.post(ApiEndpoints.transferListHistory, data: {
      'limit': limit,
      'page': page,
      if (sourceWarehouse != null) 'source_warehouse': sourceWarehouse,
      if (targetWarehouse != null) 'target_warehouse': targetWarehouse,
      if (fromDate != null) 'from_date': fromDate,
      if (toDate != null) 'to_date': toDate,
      if (search != null && search.isNotEmpty) 'search': search,
    });
    final payload = resp.data;
    final message = (payload is Map && payload['message'] is Map)
        ? Map<String, dynamic>.from(payload['message'] as Map)
        : (payload is Map ? Map<String, dynamic>.from(payload) : <String, dynamic>{});
    final rows = (message['transfers'] as List?) ?? const [];
    return (
      transfers: rows
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      total: (message['total'] as num?)?.toInt() ?? rows.length,
    );
  }

  Future<Map<String, dynamic>> submitTransfer({
    required String sourceWarehouse,
    required String targetWarehouse,
    required List<Map<String, dynamic>> lines,
    String? postingDate,
    bool direct = false,
    String? cartonPlan,
    bool checkDuplicates = false,
  }) async {
    final resp = await _dio.post(ApiEndpoints.submitTransfer, data: {
      'source_warehouse': sourceWarehouse,
      'target_warehouse': targetWarehouse,
      'lines': lines,
      if (postingDate != null) 'posting_date': postingDate,
      // One-step post of a branch pair (JARZ Manager only); omitted otherwise
      // so an older server sees exactly the request it always did.
      if (direct) 'direct': 1,
      // JSON string of the carton packing plan (replenishment sends only).
      if (cartonPlan != null) 'carton_plan': cartonPlan,
      // Ask the server to refuse (needs_confirmation) when this stock may
      // already have moved; omitted otherwise so an older server is unaffected.
      if (checkDuplicates) 'check_duplicates': 1,
    });
    final payload = resp.data;
    if (payload is Map && payload['message'] is Map) return Map<String, dynamic>.from(payload['message'] as Map);
    if (payload is Map) return Map<String, dynamic>.from(payload);
    throw Exception('Unexpected submit transfer response');
  }

  // ── Stock Handover ──────────────────────────────────────────────────────

  /// Who the user is for handovers. [posProfile] is the branch of the open
  /// shift; the server derives the branch side from it — the user never
  /// picks their own branch.
  Future<HandoverContext> getHandoverContext({
    String? posProfile,
    String? actAs,
  }) async {
    final resp = await _dio.post(ApiEndpoints.stockHandoverGetContext, data: {
      ..._handoverScope(posProfile: posProfile, actAs: actAs),
    });
    return HandoverContext.fromJson(unwrapFrappeMap(resp.data));
  }

  /// The items that may be declared between the two sides (jars only). With
  /// no [counterpartWarehouse] the server returns a union: over every
  /// possible receiver for "I sent out", over every possible sender for an
  /// "I received" whose sender is unknown. [direction] (`in` / `out`) tells
  /// the server which union; a server that does not take it ignores it.
  Future<List<HandoverItemOption>> listHandoverItems({
    required String myWarehouse,
    String? counterpartWarehouse,
    String? direction,
    String? search,
    String? actAs,
  }) async {
    final resp = await _dio.post(ApiEndpoints.stockHandoverListItems, data: {
      'my_warehouse': myWarehouse,
      if (counterpartWarehouse != null && counterpartWarehouse.isNotEmpty)
        'counterpart_warehouse': counterpartWarehouse,
      if (direction != null && direction.isNotEmpty) 'direction': direction,
      if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
      ..._handoverScope(actAs: actAs),
    });
    final message = unwrapFrappeMessage(resp.data);
    final rows = message is Map
        ? message['items']
        : (message is List ? message : null);
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((e) => HandoverItemOption.fromJson(Map<String, dynamic>.from(e)))
        .where((o) => o.itemCode.isNotEmpty)
        .toList();
  }

  /// "I received from …" ([direction] `in`; no [counterpartWarehouse] = the
  /// receiver does not know who sent it, a manager matches it) or "I sent
  /// out" (`out`, no counterpart: the stock goes into transit now and a
  /// manager matches it with the receipts).
  /// Lines without a positive quantity never leave the client.
  /// [clientRequestId] is generated once per editor session so a double tap
  /// returns the first handover instead of inserting a second.
  Future<StockHandover?> declareHandover({
    required String myWarehouse,
    String? counterpartWarehouse,
    required String direction,
    required List<Map<String, dynamic>> lines,
    String? posProfile,
    String? actAs,
    String? clientRequestId,
    String? answersSend,
  }) async {
    final outcome = await declareHandoverOutcome(
      myWarehouse: myWarehouse,
      counterpartWarehouse: counterpartWarehouse,
      direction: direction,
      lines: lines,
      posProfile: posProfile,
      actAs: actAs,
      clientRequestId: clientRequestId,
      answersSend: answersSend,
    );
    return outcome.handover;
  }

  /// Like [declareHandover], but also says whether it posted right away
  /// (`auto_matched`).
  ///
  /// "I sent out" may name its destination ([counterpartWarehouse]; blank =
  /// "I don't know", a manager matches it). An "I received" that answers a
  /// named send passes the send's name as [answersSend]. Both are left out
  /// of the body when blank, so an older server sees today's request.
  Future<HandoverDeclareOutcome> declareHandoverOutcome({
    required String myWarehouse,
    String? counterpartWarehouse,
    required String direction,
    required List<Map<String, dynamic>> lines,
    String? posProfile,
    String? actAs,
    String? clientRequestId,
    String? answersSend,
  }) async {
    final resp = await _dio.post(ApiEndpoints.stockHandoverDeclare, data: {
      'my_warehouse': myWarehouse,
      if (counterpartWarehouse != null && counterpartWarehouse.isNotEmpty)
        'counterpart_warehouse': counterpartWarehouse,
      'direction': direction,
      'lines': positiveHandoverLines(lines),
      if (answersSend != null && answersSend.isNotEmpty)
        'answers_send': answersSend,
      ..._handoverScope(posProfile: posProfile, actAs: actAs),
      if (clientRequestId != null && clientRequestId.isNotEmpty)
        'client_request_id': clientRequestId,
    });
    final flag = unwrapFrappeMap(resp.data)['auto_matched'];
    return HandoverDeclareOutcome(
      handover: _handoverFrom(resp.data),
      autoMatched: flag == true || flag == 1 || flag == '1' || flag == 'true',
    );
  }

  /// "Not ours" on a send that names this user's branch: clears the
  /// destination, so the send waits for a manager.
  ///
  /// The path is local on purpose: `ApiEndpoints` lives under `core/`, and a
  /// `core/**` edit forces a full APK instead of a Shorebird patch.
  Future<StockHandover?> declineNamedSend({
    required String name,
    String? reason,
    String? posProfile,
    String? actAs,
  }) async {
    final resp = await _dio.post(
      '/api/method/jarz_pos.api.stock_handover.decline_named_send',
      data: {
        'name': name,
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        ..._handoverScope(posProfile: posProfile, actAs: actAs),
      },
    );
    return _handoverFrom(resp.data);
  }

  Future<StockHandoverLists> listHandovers({
    String? myWarehouse,
    String? posProfile,
    String? actAs,
    int limit = 30,
  }) async {
    final resp = await _dio.post(ApiEndpoints.stockHandoverList, data: {
      if (myWarehouse != null && myWarehouse.isNotEmpty)
        'my_warehouse': myWarehouse,
      ..._handoverScope(posProfile: posProfile, actAs: actAs),
      'limit': limit,
    });
    return StockHandoverLists.fromJson(unwrapFrappeMap(resp.data));
  }

  /// Before/after history of one handover (who changed what, in order).
  ///
  /// The path is local on purpose: `ApiEndpoints` lives under `core/`, and a
  /// `core/**` edit forces a full APK instead of a Shorebird patch.
  Future<HandoverHistory> getHandoverHistory(
    String name, {
    String? posProfile,
    String? actAs,
  }) async {
    final resp = await _dio.post(
      '/api/method/jarz_pos.api.stock_handover.get_handover_history',
      data: {
        'name': name,
        ..._handoverScope(posProfile: posProfile, actAs: actAs),
      },
    );
    return HandoverHistory.fromJson(unwrapFrappeMap(resp.data));
  }

  /// [action] is `confirm`, `change` (with [lines]) or `reject` (optional
  /// [reason]).
  Future<StockHandover?> respondToHandover({
    required String name,
    required String action,
    List<Map<String, dynamic>>? lines,
    String? reason,
    String? posProfile,
    String? actAs,
    bool checkDuplicates = false,
  }) async {
    final outcome = await respondToHandoverChecked(
      name: name,
      action: action,
      lines: lines,
      reason: reason,
      posProfile: posProfile,
      actAs: actAs,
      checkDuplicates: checkDuplicates,
    );
    return outcome.handover;
  }

  /// Like [respondToHandover], but also reports a `needs_confirmation` reply
  /// (only possible with [checkDuplicates]); nothing was changed then.
  Future<HandoverRespondOutcome> respondToHandoverChecked({
    required String name,
    required String action,
    List<Map<String, dynamic>>? lines,
    String? reason,
    String? posProfile,
    String? actAs,
    bool checkDuplicates = false,
  }) async {
    final resp = await _dio.post(ApiEndpoints.stockHandoverRespond, data: {
      'name': name,
      'action': action,
      if (lines != null) 'lines': positiveHandoverLines(lines),
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      if (checkDuplicates) 'check_duplicates': 1,
      ..._handoverScope(posProfile: posProfile, actAs: actAs),
    });
    final message = unwrapFrappeMap(resp.data);
    if (_isTruthy(message['needs_confirmation'])) {
      return HandoverRespondOutcome(
        needsConfirmation: true,
        possibleDuplicates:
            PossibleDuplicate.listFrom(message['possible_duplicates']),
      );
    }
    return HandoverRespondOutcome(handover: _handoverFrom(resp.data));
  }

  static bool _isTruthy(Object? v) =>
      v == true || v == 1 || v == '1' || v == 'true';

  Future<StockHandover?> cancelHandover({
    required String name,
    String? posProfile,
    String? actAs,
  }) async {
    final resp = await _dio.post(ApiEndpoints.stockHandoverCancel, data: {
      'name': name,
      ..._handoverScope(posProfile: posProfile, actAs: actAs),
    });
    return _handoverFrom(resp.data);
  }

  // ── Transit board (managers) ─────────────────────────────────────────────

  /// Open sends, receipts to approve with the engine's suggestions, and the
  /// sides a sender can be picked from.
  Future<TransitBoard> getTransitBoard({
    String? posProfile,
    String? actAs,
  }) async {
    final resp = await _dio.post(ApiEndpoints.stockHandoverTransitBoard, data: {
      ..._handoverScope(posProfile: posProfile, actAs: actAs),
    });
    return TransitBoard.fromJson(unwrapFrappeMap(resp.data));
  }

  /// Approves one receipt. [allocations] is
  /// `[{item_code, dispatch|null, source_warehouse, qty, was_recommended,
  /// confidence}]` (non-positive rows are dropped here); [received] is the
  /// optional `{item_code: qty}` correction of what actually arrived;
  /// [version] is the board's drift token.
  Future<TransitApproveOutcome> approveReceipt({
    required String receipt,
    required List<Map<String, dynamic>> allocations,
    Map<String, double>? received,
    String? note,
    String? version,
    String? posProfile,
    String? actAs,
  }) async {
    final resp = await _dio.post(ApiEndpoints.stockHandoverApproveReceipt, data: {
      'receipt': receipt,
      'allocations': positiveAllocations(allocations),
      if (received != null && received.isNotEmpty) 'received': received,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      if (version != null && version.isNotEmpty) 'version': version,
      ..._handoverScope(posProfile: posProfile, actAs: actAs),
    });
    return TransitApproveOutcome.fromJson(unwrapFrappeMap(resp.data));
  }

  Future<TransitActionOutcome> rejectReceipt({
    required String receipt,
    required String reason,
    String? posProfile,
    String? actAs,
  }) async {
    final resp = await _dio.post(ApiEndpoints.stockHandoverRejectReceipt, data: {
      'receipt': receipt,
      'reason': reason.trim(),
      ..._handoverScope(posProfile: posProfile, actAs: actAs),
    });
    return TransitActionOutcome.fromJson(unwrapFrappeMap(resp.data));
  }

  /// Writes [lines] (`[{item_code, qty}]`) of a send off as lost. A reason is
  /// required by the server.
  Future<TransitActionOutcome> writeOffTransit({
    required String dispatch,
    required List<Map<String, dynamic>> lines,
    required String reason,
    String? posProfile,
    String? actAs,
  }) async {
    final resp =
        await _dio.post(ApiEndpoints.stockHandoverWriteOffTransit, data: {
      'dispatch': dispatch,
      'lines': positiveHandoverLines(lines),
      'reason': reason.trim(),
      ..._handoverScope(posProfile: posProfile, actAs: actAs),
    });
    return TransitActionOutcome.fromJson(unwrapFrappeMap(resp.data));
  }

  /// Moves [lines] of a send back from transit to its sender.
  Future<TransitActionOutcome> returnToSender({
    required String dispatch,
    required List<Map<String, dynamic>> lines,
    String? reason,
    String? posProfile,
    String? actAs,
  }) async {
    final resp =
        await _dio.post(ApiEndpoints.stockHandoverReturnToSender, data: {
      'dispatch': dispatch,
      'lines': positiveHandoverLines(lines),
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      ..._handoverScope(posProfile: posProfile, actAs: actAs),
    });
    return TransitActionOutcome.fromJson(unwrapFrappeMap(resp.data));
  }

  /// `{"ok": true, "handover": {...}}`, or the handover itself.
  StockHandover? _handoverFrom(Object? payload) {
    final message = unwrapFrappeMap(payload);
    final inner = message['handover'];
    if (inner is Map) {
      return StockHandover.fromJson(Map<String, dynamic>.from(inner));
    }
    if (message.containsKey('name') && message.containsKey('status')) {
      return StockHandover.fromJson(message);
    }
    return null;
  }
}

/// `{item_code, qty}` for every line with a positive, finite quantity — the
/// review step and the server both ignore the rest, so they are never sent.
List<Map<String, dynamic>> positiveHandoverLines(
  List<Map<String, dynamic>> lines,
) {
  return [
    for (final l in lines)
      if (l['item_code'] != null &&
          l['qty'] is num &&
          (l['qty'] as num).isFinite &&
          (l['qty'] as num) > 0)
        {'item_code': l['item_code'], 'qty': (l['qty'] as num).toDouble()},
  ];
}

/// `approve_receipt` allocations with a positive, finite quantity, normalised:
/// `dispatch` stays null for a direct allocation, `was_recommended` is 0/1 and
/// `confidence` a string. Rows without an item or a source are dropped.
List<Map<String, dynamic>> positiveAllocations(
  List<Map<String, dynamic>> allocations,
) {
  final out = <Map<String, dynamic>>[];
  for (final a in allocations) {
    final qty = a['qty'];
    if (a['item_code'] == null || qty is! num || !qty.isFinite || qty <= 0) {
      continue;
    }
    final source = a['source_warehouse'];
    if (source == null || source.toString().isEmpty) continue;
    final dispatch = a['dispatch'];
    final rec = a['was_recommended'];
    out.add({
      'item_code': a['item_code'],
      'dispatch':
          (dispatch == null || dispatch.toString().isEmpty) ? null : dispatch,
      'source_warehouse': source,
      'qty': qty.toDouble(),
      'was_recommended': (rec == true || rec == 1) ? 1 : 0,
      'confidence': (a['confidence'] ?? '').toString(),
    });
  }
  return out;
}
