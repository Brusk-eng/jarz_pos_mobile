import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_routes.dart';
import '../../approvals/models/pending_approvals.dart';
import '../../approvals/state/pending_approvals_provider.dart';
import '../data/checklists_repository.dart';
import '../models/checklist_models.dart';

/// Who the caller is for checklists: their locations, and whether (and
/// where) they may manage. The manager screens trust `can_manage` from here,
/// never a role guessed on the device.
final checklistContextProvider =
    FutureProvider.autoDispose<ChecklistContext>((ref) async {
      return ref.watch(checklistsRepositoryProvider).fetchContext();
    });

/// Pending checkpoints for the drawer badge, read off the approvals poll the
/// drawer already runs (`checklist_due`), so the badge costs no request.
final checklistDueCountProvider = Provider.autoDispose<int>((ref) {
  final approvals = ref.watch(pendingApprovalsProvider).valueOrNull;
  if (approvals == null) return 0;
  for (final q in approvals.queues) {
    if (q.key == PendingApprovalKeys.checklistDue) return q.count;
  }
  return 0;
});

// ── Staff: today's checklist ────────────────────────────────────────────

class MyChecklistState {
  final MyChecklist? data;
  final String? location;
  final bool isLoading;
  final Object? error;

  /// Item names with a complete / undo in flight.
  final Set<String> busy;

  const MyChecklistState({
    this.data,
    this.location,
    this.isLoading = false,
    this.error,
    this.busy = const {},
  });

  MyChecklistState copyWith({
    MyChecklist? data,
    String? location,
    bool? isLoading,
    Object? error,
    bool clearError = false,
    Set<String>? busy,
  }) => MyChecklistState(
    data: data ?? this.data,
    location: location ?? this.location,
    isLoading: isLoading ?? this.isLoading,
    error: clearError ? null : (error ?? this.error),
    busy: busy ?? this.busy,
  );
}

final myChecklistProvider =
    StateNotifierProvider.autoDispose<MyChecklistNotifier, MyChecklistState>((
      ref,
    ) {
      final notifier = MyChecklistNotifier(
        ref.watch(checklistsRepositoryProvider),
        onChanged: () => ref.invalidate(pendingApprovalsProvider),
      );
      notifier.refresh();
      return notifier;
    });

class MyChecklistNotifier extends StateNotifier<MyChecklistState> {
  final ChecklistsRepository _repository;
  final void Function() _onChanged;
  int _generation = 0;

  MyChecklistNotifier(this._repository, {required void Function() onChanged})
    : _onChanged = onChanged,
      super(const MyChecklistState(isLoading: true));

  /// Reloads the selected location. A response for a location the user has
  /// already switched away from is dropped.
  Future<void> refresh() async {
    final generation = ++_generation;
    state = state.copyWith(isLoading: true, clearError: true);
    try {
      final data = await _repository.fetchMine(location: state.location);
      if (!mounted || generation != _generation) return;
      state = state.copyWith(
        data: data,
        location: data.location ?? state.location,
        isLoading: false,
      );
    } catch (e) {
      if (!mounted || generation != _generation) return;
      state = state.copyWith(isLoading: false, error: e);
    }
  }

  Future<void> selectLocation(String location) async {
    if (location == state.location) return;
    state = state.copyWith(location: location);
    await refresh();
  }

  Future<ChecklistItem> complete(
    ChecklistItem item, {
    double? value,
    String? note,
    ({String filename, Uint8List bytes})? photo,
  }) => _mutate(
    item,
    () => _repository.completeItem(
      item.name,
      value: value,
      note: note,
      photo: photo,
    ),
  );

  Future<ChecklistItem> undo(ChecklistItem item) =>
      _mutate(item, () => _repository.undoItem(item.name));

  /// Runs a write, swaps the answer into the list, then reloads in the
  /// background so ordering and counts match the server. On refusal the list
  /// is reloaded (someone else may have ticked it) and the error rethrown for
  /// the sheet to show.
  Future<ChecklistItem> _mutate(
    ChecklistItem item,
    Future<ChecklistItem> Function() call,
  ) async {
    state = state.copyWith(busy: {...state.busy, item.name});
    try {
      final updated = await call();
      if (mounted && state.data != null && updated.name.isNotEmpty) {
        state = state.copyWith(data: state.data!.replaceItem(updated));
      }
      _onChanged();
      if (mounted) refresh();
      return updated;
    } catch (_) {
      if (mounted) refresh();
      rethrow;
    } finally {
      if (mounted) {
        state = state.copyWith(busy: {...state.busy}..remove(item.name));
      }
    }
  }
}

// ── Manager: templates and compliance ───────────────────────────────────

final checklistTemplatesProvider =
    FutureProvider.autoDispose<List<ChecklistTemplate>>((ref) async {
      return ref
          .watch(checklistsRepositoryProvider)
          .listTemplates(includeInactive: true);
    });

final checklistComplianceProvider = FutureProvider.autoDispose
    .family<ComplianceReport, ComplianceQuery>((ref, query) async {
      return ref.watch(checklistsRepositoryProvider).fetchCompliance(query);
    });

/// A checkpoint photo's bytes, cached while something shows it.
final checklistPhotoBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, String>((ref, itemName) async {
      return ref.watch(checklistsRepositoryProvider).fetchItemPhoto(itemName);
    });

// ── Push ────────────────────────────────────────────────────────────────

/// Push events a manager acts on; anything else is a staff reminder.
const checklistManagerPushEvents = {'overdue', 'missed', 'out_of_range'};

/// Where a `checklist_notification` tap lands. The event decides: a staff
/// reminder opens today's list, a problem opens the compliance view. `kind`
/// is read too because the Android tray entry forwards that key, not `event`.
String checklistRouteForPush(Map<String, dynamic> data) {
  String read(String key) => (data[key] ?? '').toString().trim();
  final event = read('event').isNotEmpty ? read('event') : read('kind');
  if (checklistManagerPushEvents.contains(event)) {
    return AppRoutes.checklistCompliance;
  }
  final route = read('route');
  if (route == AppRoutes.checklistCompliance) return route;
  return AppRoutes.checklist;
}

/// Called by the push bridge on a `checklist_notification`: refresh whatever
/// checklist screen is open, and the badge. Never starts a screen's fetch.
void refreshChecklistsAfterPush(Ref ref) {
  ref.invalidate(pendingApprovalsProvider);
  if (ref.exists(myChecklistProvider)) {
    ref.read(myChecklistProvider.notifier).refresh();
  }
  ref.invalidate(checklistComplianceProvider);
}
