import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/network/studio_api.dart';
import '../../core/roles/studio_role.dart';
import '../../data/models/studio_enums.dart';
import '../../data/models/studio_models.dart';
import '../session/state/studio_session_notifier.dart';

/// The campaigns calls (CAMPAIGNS_SPEC section 3): the list, one campaign,
/// the controlled topic and kind lists, and the writes.
class CampaignsRepository {
  CampaignsRepository(this._api);
  final StudioApi _api;

  Future<CampaignList> list(CampaignListArgs a) => _api.campaignsList(
    state: a.state,
    kind: a.kind,
    q: a.q.isEmpty ? null : a.q,
  );

  Future<Campaign> get(String id) => _api.campaignsGet(campaignId: id);

  Future<CampaignTopics> topics() => _api.campaignsTopics();

  /// `campaigns.create`: the new campaign, or the open ones with the same
  /// topic and kind (`similar`, nothing was made) until [confirmNew]. The typed
  /// call returns only a `Campaign`, so the raw call reads either answer.
  Future<CampaignCreateResult> create({
    required String topic,
    required String kind,
    String? flavour,
    String? launch,
    String? owner,
    String? driveFolder,
    String? note,
    bool confirmNew = false,
    required String requestId,
  }) async {
    final d = await _api.call(
      '${studioMethodPrefix}campaigns.create',
      params: {
        'topic': topic,
        'kind': kind,
        'flavour': ?flavour,
        'launch': ?launch,
        'owner': ?owner,
        'drive_folder': ?driveFolder,
        'note': ?note,
        if (confirmNew) 'confirm_new': true,
        'request_id': requestId,
      },
    );
    final m = Map<String, dynamic>.from(d as Map);
    if (m['similar'] is List && m['id'] == null) {
      return CampaignCreateResult(similar: CampaignSimilar.fromJson(m).similar);
    }
    return CampaignCreateResult(campaign: Campaign.fromJson(m));
  }

  Future<Campaign> update(
    String id,
    Map<String, dynamic> fields, {
    String? baseModified,
  }) => _api.campaignsUpdate(
    campaignId: id,
    fields: fields,
    baseModified: baseModified,
  );

  Future<Campaign> close(String id, {bool markRestNotUsed = false}) =>
      _api.campaignsClose(
        campaignId: id,
        markRestNotUsed: markRestNotUsed ? true : null,
        requestId: const Uuid().v4(),
      );

  Future<Campaign> reopen(String id) =>
      _api.campaignsReopen(campaignId: id, requestId: const Uuid().v4());
}

final campaignsRepositoryProvider = Provider<CampaignsRepository>(
  (ref) => CampaignsRepository(ref.watch(studioApiProvider)),
);

/// What the list asks for: `active` or `done`, a kind, a search text.
class CampaignListArgs {
  const CampaignListArgs({this.state = 'active', this.kind, this.q = ''});

  final String state;
  final String? kind;
  final String q;

  @override
  bool operator ==(Object other) =>
      other is CampaignListArgs &&
      other.state == state &&
      other.kind == kind &&
      other.q == q;

  @override
  int get hashCode => Object.hash(state, kind, q);
}

final campaignListProvider = FutureProvider.autoDispose
    .family<CampaignList, CampaignListArgs>(
      (ref, a) => ref.watch(campaignsRepositoryProvider).list(a),
    );

final campaignProvider = FutureProvider.autoDispose.family<Campaign, String>(
  (ref, id) => ref.watch(campaignsRepositoryProvider).get(id),
);

final campaignTopicsProvider = FutureProvider.autoDispose<CampaignTopics>(
  (ref) => ref.watch(campaignsRepositoryProvider).topics(),
);

/// The founder and the marketing lead create, edit and close campaigns.
final canManageCampaignsProvider = Provider<bool>((ref) {
  final role = ref.watch(studioSessionProvider).valueOrNull?.primaryRole;
  return role == StudioRole.founder || role == StudioRole.lead;
});

/// Only the founder opens a closed campaign again.
final canReopenCampaignProvider = Provider<bool>(
  (ref) =>
      ref.watch(studioSessionProvider).valueOrNull?.primaryRole ==
      StudioRole.founder,
);

// ------------------------------------------------------------------ logic

/// The step strip of a campaign, in order.
const campaignSteps = [
  StudioCampaignStatus.making,
  StudioCampaignStatus.inReview,
  StudioCampaignStatus.ready,
  StudioCampaignStatus.live,
  StudioCampaignStatus.done,
];

/// The kinds a campaign can have, in the server's order.
final campaignKinds = [
  for (final k in StudioCampaignKind.values)
    if (k != StudioCampaignKind.unknown) k,
];

/// The result of `campaigns.create`: [campaign], or [similar] with no campaign.
class CampaignCreateResult {
  const CampaignCreateResult({this.campaign, this.similar = const []});

  final Campaign? campaign;
  final List<CampaignRow> similar;

  bool get isSimilar => campaign == null;
}

/// How a piece of a campaign reads on its card.
enum CampaignPieceState {
  waiting,
  sentBack,
  inAds,
  posted,
  approved,
  parked,
  inProgress,
}

CampaignPieceState campaignPieceState(CampaignPiece p) {
  if (p.parked != null) return CampaignPieceState.parked;
  if (p.inAds) return CampaignPieceState.inAds;
  if (p.posted) return CampaignPieceState.posted;
  if (p.waiting) return CampaignPieceState.waiting;
  final outcome = p.currentVersion?.outcome;
  if (outcome == ReviewOutcome.fix) return CampaignPieceState.sentBack;
  if (outcome == ReviewOutcome.approved) return CampaignPieceState.approved;
  return CampaignPieceState.inProgress;
}

/// A group of pieces that share an idea (hooks of one idea sit together).
class IdeaGroup {
  const IdeaGroup(this.name, this.pieces);

  /// Null for pieces with no `idea_group`.
  final String? name;
  final List<CampaignPiece> pieces;
}

/// The pieces whose current version is in [round] (all when null), grouped by
/// `idea_group` in the order the ideas first appear; pieces with no idea come
/// last as one group with a null name.
List<IdeaGroup> groupByIdea(List<CampaignPiece> pieces, {int? round}) {
  final named = <String, List<CampaignPiece>>{};
  final loose = <CampaignPiece>[];
  for (final p in pieces) {
    if (round != null && p.currentVersion?.round != round) continue;
    final g = p.ideaGroup;
    if (g == null || g.trim().isEmpty) {
      loose.add(p);
    } else {
      named.putIfAbsent(g, () => []).add(p);
    }
  }
  return [
    for (final e in named.entries) IdeaGroup(e.key, e.value),
    if (loose.isNotEmpty) IdeaGroup(null, loose),
  ];
}
