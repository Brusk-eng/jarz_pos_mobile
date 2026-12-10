import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/studio_api.dart';
import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../../data/paging.dart';
import '../../../shared/hide_stories.dart';
import '../../../shared/studio_mode.dart';
import '../state/piece_filters.dart';

class PiecesRepository {
  PiecesRepository(this._api, {this.excludeFormat, this.mode});
  final StudioApi _api;

  /// `organic` or `paid` for the founder and the lead (the Organic / Paid
  /// switch), null for the other roles: the server then does not filter by use.
  final String? mode;

  /// `story` while the Hide stories switch is on: the server leaves those
  /// formats out of the board, the list, This week and Ready.
  final String? excludeFormat;

  Future<PieceBoard> board({
    String? assignee,
    String? format,
    String? persona,
    String? situation,
    String? layer,
    String? flavourId,
    String? q,
    bool? includeParked,
    String? batch,
    String? week,
    String? verdict,
    String? route,
    bool? readyForAds,
    bool? needsVerdict,
    String? sort,
  }) => _api.piecesBoard(
    excludeFormat: excludeFormat,
    mode: mode,
    batch: batch,
    week: week,
    verdict: verdict,
    route: route,
    readyForAds: readyForAds,
    needsVerdict: needsVerdict,
    sort: sort,
    assignee: assignee,
    format: format,
    persona: persona,
    situation: situation,
    layer: layer,
    flavourId: flavourId,
    q: q,
    includeParked: includeParked,
  );

  Future<PieceListPage> list({
    String? stage,
    String? assignee,
    String? format,
    String? q,
    bool? parked,
    String? situation,
    String? batch,
    String? week,
    String? verdict,
    String? route,
    bool? readyForAds,
    bool? needsVerdict,
    String? sort,
    String? after,
  }) => _api.piecesList(
    excludeFormat: excludeFormat,
    mode: mode,
    situation: situation,
    batch: batch,
    week: week,
    verdict: verdict,
    route: route,
    readyForAds: readyForAds,
    needsVerdict: needsVerdict,
    sort: sort,
    stage: stage,
    assignee: assignee,
    format: format,
    q: q,
    parked: parked,
    after: after,
  );

  Future<ThisWeek> thisWeek({String? weekStart}) => _api.piecesThisWeek(
    weekStart: weekStart,
    excludeFormat: excludeFormat,
    mode: mode,
  );

  /// The Ready view: ready to use, waiting for the founder's tap, next 14 days.
  /// [countsOnly] leaves the items out (the card on Today).
  Future<ReadyView> ready({bool countsOnly = false}) => _api.piecesReady(
    excludeFormat: excludeFormat,
    mode: mode,
    countsOnly: countsOnly ? true : null,
  );

  Future<StudioPiece> get(String id) => _api.piecesGet(pieceId: id);

  Future<StudioPiece> create({
    required String title,
    required String format,
    String? titleAr,
    String? persona,
    String? situation,
    String? layer,
    List<String>? flavourIds,
    String? assignee,
    String? dueDate,
    String? note,
    String? requestId,
  }) => _api.piecesCreate(
    title: title,
    format: format,
    titleAr: titleAr,
    persona: persona,
    situation: situation,
    layer: layer,
    flavourIds: flavourIds,
    assignee: assignee,
    dueDate: dueDate,
    note: note,
    requestId: requestId,
  );

  Future<StudioPiece> update(
    String id,
    Map<String, dynamic> fields, {
    String? baseModified,
  }) => _api.piecesUpdate(
    pieceId: id,
    fields: fields,
    baseModified: baseModified,
  );

  Future<StudioPiece> assign(
    String id, {
    String? assignee,
    String? assigneeTeam,
    String? dueDate,
    String? baseModified,
  }) => _api.piecesAssign(
    pieceId: id,
    assignee: assignee,
    assigneeTeam: assigneeTeam,
    dueDate: dueDate,
    baseModified: baseModified,
  );

  Future<StudioPiece> park(String id, String reason, {String? requestId}) =>
      _api.piecesPark(pieceId: id, reason: reason, requestId: requestId);

  Future<StudioPiece> unpark(String id, {String? requestId}) =>
      _api.piecesUnpark(pieceId: id, requestId: requestId);

  /// Stops the piece for good (founder and lead). A reason is required.
  Future<StudioPiece> reject(String id, String reason, {String? requestId}) =>
      _api.piecesReject(pieceId: id, reason: reason, requestId: requestId);

  /// Brings a rejected piece back (founder only). A reason is required.
  Future<StudioPiece> unreject(String id, String reason, {String? requestId}) =>
      _api.piecesUnreject(pieceId: id, reason: reason, requestId: requestId);

  /// Paid mode: the creatives for ads in four groups.
  Future<PaidView> paidView() =>
      _api.piecesPaidView(excludeFormat: excludeFormat);

  /// Moves to the stage named [to]. A refused move throws `StudioGateFailed`
  /// with the reasons in `problems`; nothing changed.
  Future<StudioPiece> move(
    String id,
    String to, {
    String? reason,
    String? skipShootReason,
    String? baseModified,
    String? requestId,
  }) => _api.piecesMove(
    pieceId: id,
    to: to,
    reason: reason,
    skipShootReason: skipShootReason,
    baseModified: baseModified,
    requestId: requestId,
  );

  Future<HistoryItemPage> history(String id, {String? after}) =>
      _api.piecesHistory(pieceId: id, after: after);

  Future<PieceVersion> addVersion({
    required String pieceId,
    required String kind,
    List<String>? mediaIds,
    List<String>? frames,
    String? title,
    String? requestId,
  }) => _api.versionsAdd(
    pieceId: pieceId,
    kind: kind,
    mediaIds: mediaIds,
    frames: frames,
    title: title,
    requestId: requestId,
  );
}

final piecesRepositoryProvider = Provider<PiecesRepository>(
  (ref) => PiecesRepository(
    ref.watch(studioApiProvider),
    excludeFormat: ref.watch(excludeFormatProvider),
    mode: ref.watch(modeParamProvider),
  ),
);

/// The stage board. Invalidate after a move.
final pieceBoardProvider = FutureProvider.autoDispose<PieceBoard>((ref) {
  final f = ref.watch(pieceFiltersProvider);
  return ref
      .watch(piecesRepositoryProvider)
      .board(
        assignee: f.assignee,
        format: f.format,
        persona: f.persona,
        situation: f.situation,
        flavourId: f.flavourId,
        q: f.q.isEmpty ? null : f.q,
        batch: f.batch,
        week: f.week,
        verdict: f.verdict,
        route: f.route,
        readyForAds: f.readyForAds,
        needsVerdict: f.needsVerdict,
        sort: f.sort,
      );
});

final thisWeekProvider = FutureProvider.autoDispose<ThisWeek>(
  (ref) => ref.watch(piecesRepositoryProvider).thisWeek(),
);

/// The Ready view's three sections. Read again when the switch moves.
final readyViewProvider = FutureProvider.autoDispose<ReadyView>(
  (ref) => ref.watch(piecesRepositoryProvider).ready(),
);

/// Paid mode of the Pieces tab: ready for ads, in ads now, ran before and
/// needs a fix.
final paidViewProvider = FutureProvider.autoDispose<PaidView>(
  (ref) => ref.watch(piecesRepositoryProvider).paidView(),
);

/// The pieces the board's Rejected fold opens on a tap (the same filters as
/// the list, stage Rejected).
final rejectedPiecesProvider = FutureProvider.autoDispose<PieceListPage>((ref) {
  final f = ref.watch(pieceFiltersProvider);
  return ref
      .watch(piecesRepositoryProvider)
      .list(
        stage: PieceStage.rejected.wire,
        assignee: f.assignee,
        format: f.format,
        q: f.q.isEmpty ? null : f.q,
        situation: f.situation,
        batch: f.batch,
        week: f.week,
        verdict: f.verdict,
        route: f.route,
        readyForAds: f.readyForAds,
        needsVerdict: f.needsVerdict,
        sort: f.sort,
      );
});

/// Only the three numbers (the one-line card on Today).
final readyCountsProvider = FutureProvider.autoDispose<ReadyView>(
  (ref) => ref.watch(piecesRepositoryProvider).ready(countsOnly: true),
);

/// Stage filter for the flat piece list (wire value, e.g. `In review`).
final piecesStageFilterProvider = StateProvider<String?>((ref) => null);

final piecesProvider =
    AsyncNotifierProvider<PiecesNotifier, PagedState<PieceSummary>>(
      PiecesNotifier.new,
    );

class PiecesNotifier extends PagedNotifier<PieceSummary> {
  @override
  Future<PieceListPage> fetchPage(String? after) => ref
      .read(piecesRepositoryProvider)
      .list(stage: ref.watch(piecesStageFilterProvider), after: after);
}

/// One piece with its lifecycle writes.
final pieceProvider =
    AsyncNotifierProvider.family<PieceNotifier, StudioPiece, String>(
      PieceNotifier.new,
    );

class PieceNotifier extends EntityNotifier<StudioPiece> {
  PiecesRepository get _repo => ref.read(piecesRepositoryProvider);

  @override
  Future<StudioPiece> fetch(String id) => _repo.get(id);

  @override
  StudioPiece parse(Object? json) =>
      StudioPiece.fromJson(Map<String, dynamic>.from(json as Map));

  @override
  String? modifiedOf(StudioPiece value) => value.modified;

  Future<void> move(
    String to, {
    String? reason,
    String? skipShootReason,
    String? requestId,
  }) async {
    await mutate(
      call: () => _repo.move(
        arg,
        to,
        reason: reason,
        skipShootReason: skipShootReason,
        baseModified: baseModified,
        requestId: requestId,
      ),
    );
  }

  Future<void> reject(String reason, {String? requestId}) =>
      mutate(call: () => _repo.reject(arg, reason, requestId: requestId));

  Future<void> unreject(String reason, {String? requestId}) =>
      mutate(call: () => _repo.unreject(arg, reason, requestId: requestId));

  Future<void> park(String reason, {String? requestId}) =>
      mutate(call: () => _repo.park(arg, reason, requestId: requestId));

  Future<void> unpark({String? requestId}) =>
      mutate(call: () => _repo.unpark(arg, requestId: requestId));

  Future<void> assign({
    String? assignee,
    String? assigneeTeam,
    String? dueDate,
  }) => mutate(
    call: () => _repo.assign(
      arg,
      assignee: assignee,
      assigneeTeam: assigneeTeam,
      dueDate: dueDate,
      baseModified: baseModified,
    ),
  );

  Future<void> edit(Map<String, dynamic> fields) =>
      mutate(call: () => _repo.update(arg, fields, baseModified: baseModified));
}

/// The change history of a piece, newest first.
final pieceHistoryProvider = FutureProvider.autoDispose
    .family<HistoryItemPage, String>(
      (ref, id) => ref.watch(piecesRepositoryProvider).history(id),
    );
