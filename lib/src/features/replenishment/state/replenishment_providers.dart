import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/frappe_error_message.dart';
import '../../stock_transfer/data/stock_handover_models.dart';
import '../../stock_transfer/data/stock_transfer_service.dart';
import '../data/models/branch_replenishment.dart';
import '../data/replenishment_draft_store.dart';
import '../data/replenishment_service.dart';
import '../domain/carton_packing.dart';
import '../domain/linked_allocation.dart';
import '../domain/replenishment_draft.dart';

/// What the factory should send today.
///
/// Not auto-disposed on a timer and not polled: the numbers move with the
/// day's sales, and a list that reshuffles under the hand loading the van is
/// worse than one that is ten minutes old. Refresh is an explicit action, plus
/// an automatic one after a send.
final replenishmentPlanProvider =
    FutureProvider.autoDispose<ReplenishmentPlan>((ref) {
  return ref.watch(replenishmentServiceProvider).getPlan();
});

/// The branch the user picked, or null while they have not picked one — in
/// which case the screen falls back to [defaultBranchWarehouse]. Kept null
/// rather than eagerly resolved so a refresh that changes which branch is
/// worst does not yank the selection out from under someone mid-typing.
final selectedBranchWarehouseProvider =
    StateProvider.autoDispose<String?>((ref) => null);

/// Warehouses ticked in the all-branches matrix: the Send action goes to these
/// and only these. Starts empty on purpose, so a send is always a deliberate
/// tick and never "everything that happened to be on screen".
final selectedSendWarehousesProvider =
    StateProvider.autoDispose<Set<String>>((ref) => const <String>{});

/// The factory's free stock of [itemCode]: what the plan says the source holds,
/// falling back to the per-row figure on older payloads.
double factoryPoolFor(ReplenishmentPlan plan, String itemCode) {
  final listed = plan.source.available[itemCode];
  if (listed != null) return listed;
  var best = 0.0;
  for (final branch in plan.branches) {
    for (final item in branch.items) {
      if (item.itemCode == itemCode && item.availableAtSource > best) {
        best = item.availableAtSource;
      }
    }
  }
  return best;
}

/// Large cartons the preparer has in hand, per branch warehouse.
///
/// Not auto-disposed: the number is remembered for the session, so reopening
/// the packing guide does not reset it to zero.
final largeCartonsInHandProvider = StateProvider.family<int, String>(
  (ref, warehouse) => 0,
);

/// Cartons the packer has ticked off in the packing guide, per branch
/// warehouse, keyed by [cartonPackKey]. Kept for the app session so closing
/// and reopening the guide mid-packing does not lose the ticks.
final packedCartonsProvider = StateProvider.family<Set<String>, String>(
  (ref, warehouse) => const <String>{},
);

/// The outcome of the last send, kept on screen until the next attempt.
class ReplenishmentSendResult {
  const ReplenishmentSendResult.sent({
    required this.branchLabel,
    required this.lineCount,
    required this.totalQty,
    required this.stockEntry,
    this.handover = '',
    this.pending = false,
  }) : success = true,
       error = null,
       failedItemName = null;

  const ReplenishmentSendResult.failed({
    required this.branchLabel,
    required this.error,
    required this.failedItemName,
  }) : success = false,
       lineCount = 0,
       totalQty = 0,
       stockEntry = '',
       handover = '',
       pending = false;

  final bool success;
  final String branchLabel;
  final int lineCount;
  final double totalQty;
  final String stockEntry;

  /// Set when the branch must confirm before anything moves: `submit_transfer`
  /// answered `pending: true` with a handover name instead of a Stock Entry.
  final String handover;
  final bool pending;

  /// The raw failure, so the screen can run it through the app's own error
  /// presenter instead of this layer guessing at wording.
  final Object? error;

  /// The row the server complained about, when its message named one.
  final String? failedItemName;
}

/// Typed quantities, held as OVERRIDES rather than a seeded copy.
///
/// A row with no entry here reads its quantity straight off the plan's
/// `send_now`, so nothing has to be copied when the payload arrives and there
/// is no window where the screen shows stale figures. [generation] changes
/// whenever the overrides are dropped, and the rows key their text controllers
/// on it so the fields re-read their initial value.
class ReplenishmentDraft {
  const ReplenishmentDraft({
    this.edits = const {},
    this.generation = 0,
    this.sending = false,
    this.result,
  });

  final Map<String, Map<String, double>> edits;
  final int generation;
  final bool sending;
  final ReplenishmentSendResult? result;

  double qtyFor(String warehouse, ReplenishmentItem item) =>
      edits[warehouse]?[item.itemCode] ?? item.sendNow;

  /// Whether [item] carries a hand-typed figure that differs from the plan.
  bool isEdited(String warehouse, ReplenishmentItem item) {
    final typed = edits[warehouse]?[item.itemCode];
    return typed != null && typed != item.sendNow;
  }

  /// How many of [branch]'s rows differ from the recommendation.
  int editedCount(ReplenishmentBranch branch) => branch.items
      .where((item) => isEdited(branch.warehouse, item))
      .length;

  Map<String, double> quantitiesFor(ReplenishmentBranch branch) => {
    for (final item in branch.items)
      item.itemCode: qtyFor(branch.warehouse, item),
  };

  ReplenishmentDraft copyWith({
    Map<String, Map<String, double>>? edits,
    int? generation,
    bool? sending,
    ReplenishmentSendResult? result,
    bool clearResult = false,
  }) {
    return ReplenishmentDraft(
      edits: edits ?? this.edits,
      generation: generation ?? this.generation,
      sending: sending ?? this.sending,
      result: clearResult ? null : (result ?? this.result),
    );
  }
}

class ReplenishmentDraftNotifier extends AutoDisposeNotifier<ReplenishmentDraft> {
  /// Clock for the draft's one-day life; replaced in tests.
  static DateTime Function() now = DateTime.now;

  @override
  ReplenishmentDraft build() {
    Future.microtask(_restore);
    return const ReplenishmentDraft();
  }

  /// Reads today's saved draft back from the phone. Anything typed in the
  /// moment before it arrived wins over the stored figure.
  Future<void> _restore() async {
    final Map<String, Map<String, double>> stored;
    try {
      stored = await ref.read(replenishmentDraftStoreProvider).load(now());
    } catch (_) {
      return;
    }
    if (stored.isEmpty) return;
    final merged = <String, Map<String, double>>{
      for (final entry in stored.entries)
        entry.key: Map<String, double>.from(entry.value),
    };
    for (final entry in state.edits.entries) {
      (merged[entry.key] ??= <String, double>{}).addAll(entry.value);
    }
    state = state.copyWith(edits: merged, generation: state.generation + 1);
  }

  void _setEdits(Map<String, Map<String, double>> edits, {bool rekey = false}) {
    state = state.copyWith(
      edits: edits,
      generation: rekey ? state.generation + 1 : null,
    );
    _persist();
  }

  void _persist() {
    final store = ref.read(replenishmentDraftStoreProvider);
    store.save(state.edits, now()).catchError((_) {});
  }

  Map<String, Map<String, double>> _copyEdits() => {
    for (final entry in state.edits.entries)
      entry.key: Map<String, double>.from(entry.value),
  };

  /// Records a typed figure. Typing the recommended number back drops the
  /// override, so the row follows the plan again and stops counting as a
  /// change in the draft.
  void setQty(
    String warehouse,
    String itemCode,
    double qty, {
    double? recommended,
  }) {
    final value = qty < 0 ? 0.0 : qty;
    final next = _copyEdits();
    final row = next[warehouse] ??= <String, double>{};
    if (recommended != null && value == recommended) {
      row.remove(itemCode);
      if (row.isEmpty) next.remove(warehouse);
    } else {
      row[itemCode] = value;
    }
    _setEdits(next);
  }

  /// Sets [warehouse]'s quantity of [itemCode] and moves the difference
  /// to/from the factory pool or the other branches (see [applyLinkedQty]).
  /// Every changed cell goes through the same override map the hand-typed
  /// quantities use, so it persists the same way.
  void setLinkedQty(
    ReplenishmentPlan plan,
    String warehouse,
    String itemCode,
    double desired,
  ) {
    final items = <String, ReplenishmentItem>{};
    for (final branch in plan.branches) {
      for (final item in branch.items) {
        if (item.itemCode == itemCode) items[branch.warehouse] = item;
      }
    }
    if (!items.containsKey(warehouse)) return;
    final result = applyLinkedQty(
      pool: factoryPoolFor(plan, itemCode),
      branches: [
        for (final entry in items.entries)
          LinkedBranchQty(
            warehouse: entry.key,
            qty: state.qtyFor(entry.key, entry.value),
            onHand: entry.value.onHand,
            sellsPerDay: entry.value.sellsPerDay,
          ),
      ],
      target: warehouse,
      desired: desired,
    );
    final next = _copyEdits();
    var changed = false;
    result.forEach((wh, qty) {
      final item = items[wh]!;
      if (qty == state.qtyFor(wh, item)) return;
      changed = true;
      final row = next[wh] ??= <String, double>{};
      if (qty == item.sendNow) {
        row.remove(itemCode);
        if (row.isEmpty) next.remove(wh);
      } else {
        row[itemCode] = qty;
      }
    });
    if (changed) _setEdits(next);
  }

  /// Throws away every branch's draft.
  void resetAll() => _setEdits(<String, Map<String, double>>{}, rekey: true);

  /// Throws away [warehouse]'s draft so every row shows the recommendation.
  void resetBranch(String warehouse) {
    final next = _copyEdits()..remove(warehouse);
    _setEdits(next, rekey: true);
  }

  /// Re-reads the plan but keeps what was typed (the generation change only
  /// makes the rows re-read their quantity from the kept overrides).
  void refreshPlan() {
    state = state.copyWith(generation: state.generation + 1);
    ref.invalidate(replenishmentPlanProvider);
  }

  /// Asks another branch to hand [lines] to [targetWarehouse] through the same
  /// `submit_transfer` path the factory send uses. The server turns a
  /// branch-to-branch transfer into a pending handover the other side confirms.
  /// Returns null on success, the raw error otherwise.
  Future<Object?> requestMove({
    required String fromWarehouse,
    required String targetWarehouse,
    required List<Map<String, dynamic>> lines,
  }) async {
    if (state.sending || lines.isEmpty) return null;
    state = state.copyWith(sending: true);
    try {
      await ref
          .read(stockTransferServiceProvider)
          .submitTransfer(
            sourceWarehouse: fromWarehouse,
            targetWarehouse: targetWarehouse,
            lines: lines,
          );
      state = state.copyWith(sending: false);
      refreshPlan();
      return null;
    } catch (error) {
      state = state.copyWith(sending: false);
      return error;
    }
  }

  void clearResult() {
    if (state.result == null) return;
    state = state.copyWith(clearResult: true);
  }

  /// Sends exactly what is typed for [branch] through `submit_transfer`.
  ///
  /// Reuses the Stock Transfer transport on purpose: this screen decides WHAT
  /// to move, it is not a second way to move things, and a divergent client
  /// for the same endpoint is how the two screens would drift apart.
  Future<bool> send({
    required ReplenishmentBranch branch,
    required String sourceWarehouse,
    bool checkDuplicates = true,
    Future<bool> Function(List<PossibleDuplicate> duplicates)? confirmDuplicates,
  }) async {
    if (state.sending) return false;
    final quantities = state.quantitiesFor(branch);
    final lines = sendLines(branch, quantities);
    if (lines.isEmpty) return false;
    final totals = totalsFor(branch, quantities);
    // The same plan the packing guide shows, so the receiving branch sees the
    // cartons the packer saw. Nothing is sent when there is nothing to pack.
    final packing = packCartons(
      packLinesFor(branch, quantities),
      largeInHand: ref.read(largeCartonsInHandProvider(branch.warehouse)),
    );

    state = state.copyWith(sending: true, clearResult: true);
    try {
      final response = await ref
          .read(stockTransferServiceProvider)
          .submitTransfer(
            sourceWarehouse: sourceWarehouse,
            targetWarehouse: branch.warehouse,
            lines: lines,
            cartonPlan: packing.isEmpty
                ? null
                : jsonEncode(cartonPlanToJson(packing)),
            checkDuplicates: checkDuplicates,
          );
      final outcome = TransferSubmitOutcome.fromJson(response);
      if (outcome.needsConfirmation) {
        // Nothing was posted. Ask; on "send anyway" re-send this one branch
        // with the check off, otherwise leave it unsent (and ticked).
        state = state.copyWith(sending: false);
        final go = confirmDuplicates == null
            ? false
            : await confirmDuplicates(outcome.possibleDuplicates);
        if (!go) return false;
        return send(
          branch: branch,
          sourceWarehouse: sourceWarehouse,
          checkDuplicates: false,
        );
      }
      state = state.copyWith(
        sending: false,
        edits: {
          for (final entry in state.edits.entries)
            if (entry.key != branch.warehouse)
              entry.key: Map<String, double>.from(entry.value),
        },
        generation: state.generation + 1,
        result: ReplenishmentSendResult.sent(
          branchLabel: branch.displayName,
          lineCount: totals.lineCount,
          totalQty: totals.totalQty,
          stockEntry: outcome.stockEntry ?? '',
          handover: outcome.handover ?? '',
          pending: outcome.pending,
        ),
      );
      _persist();
      ref.invalidate(replenishmentPlanProvider);
      return true;
    } catch (error) {
      // Freeze what was typed into the overrides. Untouched rows were reading
      // through to the plan, and a background refresh would otherwise quietly
      // reset them — the one thing a failed send must never do.
      final failed = failedItemFromError(
        extractFrappeErrorMessage(error, fallback: ''),
        branch,
      );
      state = state.copyWith(
        sending: false,
        edits: {
          for (final entry in state.edits.entries)
            entry.key: Map<String, double>.from(entry.value),
          branch.warehouse: quantities,
        },
        result: ReplenishmentSendResult.failed(
          branchLabel: branch.displayName,
          error: error,
          failedItemName: failed?.displayName,
        ),
      );
      _persist();
      return false;
    }
  }
}

final replenishmentDraftProvider =
    NotifierProvider.autoDispose<ReplenishmentDraftNotifier, ReplenishmentDraft>(
      ReplenishmentDraftNotifier.new,
    );
