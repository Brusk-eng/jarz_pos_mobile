// HAND-WRITTEN sample data and behaviour for the `campaigns` group
// (CAMPAIGNS_SPEC section 3). Not generated: swap for the backend's contract
// fixtures when they land. Imported only by the fake API.

import '../studio_error.dart';

/// One piece of a fake campaign.
class _P {
  _P(
    this.id,
    this.title, {
    this.format = 'reel',
    this.idea,
    this.hook,
    this.stage = 'In review',
    this.round = 1,
    this.outcome,
    this.waiting = false,
    this.posted = false,
    this.inAds = false,
    this.sell,
  });

  final String id;
  final String title;
  final String format;
  final String? flavour = null;
  final String? idea;
  final String? hook;
  String stage;
  final int round;
  String? outcome;
  final bool waiting;
  final bool posted;
  final bool inAds;
  String? parked;
  final double? sell;
}

class _C {
  _C({
    required this.id,
    required this.topic,
    required this.kind,
    required this.month,
    this.flavour,
    this.driveFolder,
    this.note,
    this.round = 1,
    this.closed = false,
    this.noDate = false,
    this.owner,
    this.launch,
    this.activity = '2026-12-20T10:00:00+02:00',
    List<_P>? pieces,
  }) : pieces = pieces ?? [];

  final String id;
  final String topic;
  final String kind;
  final String month;
  String? flavour; // a flavour id
  String? driveFolder;
  String? note;
  int round;
  bool closed;
  bool noDate;
  String? owner; // a person key
  String? launch; // a moment id
  String activity;
  final List<_P> pieces;
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// The campaigns of the running fake, written to the spec's wire shapes.
class FakeCampaigns {
  FakeCampaigns({required this.role}) {
    _all.addAll([
      _C(
        id: 'CMP-00001',
        topic: 'Carrot Cheesecake',
        kind: 'Launch',
        month: '2026-12-01',
        flavour: 'carrot-cheesecake',
        noDate: true,
        launch: 'MOM-00031',
        owner: 'ali',
        round: 2,
        driveFolder: 'Jarz/Shoots/Carrot launch',
        note: 'Reels for the Carrot Cheesecake launch.',
        pieces: [
          _P(
            'PC-00163',
            'Pour reveal',
            idea: 'Pour reveal',
            hook: 'h1',
            round: 2,
            waiting: true,
            sell: 4.1,
          ),
          _P(
            'PC-00500',
            'Pour reveal, close',
            idea: 'Pour reveal',
            hook: 'h2',
            stage: 'Approved',
            outcome: 'Approved',
            round: 1,
          ),
          _P(
            'PC-00371',
            'Spoon through',
            format: 'static',
            idea: 'Spoon through',
            stage: 'Approved',
            outcome: 'Approved',
            round: 2,
          ),
          _P(
            'PC-00380',
            'First bite',
            idea: 'First bite',
            hook: 'h1',
            stage: 'Posted',
            outcome: 'Approved',
            posted: true,
            inAds: true,
          ),
        ],
      ),
      _C(
        id: 'CMP-00002',
        topic: 'Hot chocolate cups',
        kind: 'Tease',
        month: '2026-12-01',
        noDate: true,
        activity: '2026-12-18T09:00:00+02:00',
        pieces: [
          _P(
            'PC-00501',
            'Cup pour',
            idea: 'Cup pour',
            stage: 'Approved',
            outcome: 'Approved',
          ),
        ],
      ),
      _C(
        id: 'CMP-00003',
        topic: 'Mango Cheesecake',
        kind: 'Launch',
        month: '2026-11-01',
        flavour: 'mango-cheesecake',
        closed: true,
        activity: '2026-12-02T12:00:00+02:00',
        pieces: [
          _P(
            'PC-00100',
            'Mango pour',
            idea: 'Mango pour',
            stage: 'Posted',
            posted: true,
          ),
        ],
      ),
    ]);
  }

  final String role;
  final _all = <_C>[];
  var _n = 3;

  bool get _canWrite => role == 'founder' || role == 'lead';

  static const topics = [
    'Carrot Cheesecake',
    'Hot chocolate cups',
    'Mango Cheesecake',
    'Blueberry Cheesecake',
    'Brand',
    'One-offs',
  ];

  _C? _find(Object? id) {
    for (final c in _all) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Like the fake's other reads by id, an id it does not know answers the
  /// first campaign (the generic endpoint tests call with a dummy id).
  _C _get(Object? id) => _find(id) ?? _all.first;

  String _title(_C c) {
    final m = int.parse(c.month.substring(5, 7));
    return '${c.topic} · ${c.kind} · ${_months[m - 1]} ${c.month.substring(0, 4)}';
  }

  String _status(_C c) {
    if (c.closed) return 'Done';
    if (c.pieces.any((p) => p.stage == 'In review')) return 'In review';
    if (c.pieces.any(
      (p) =>
          const {'Idea', 'Scripting', 'Shooting', 'Editing'}.contains(p.stage),
    )) {
      return 'Making';
    }
    if (c.pieces.any((p) => p.posted || p.inAds)) return 'Live';
    return 'Ready';
  }

  static const _flavourNames = {
    'carrot-cheesecake': 'Carrot Cheesecake',
    'mango-cheesecake': 'Mango Cheesecake',
    'blueberry-cheesecake': 'Blueberry Cheesecake',
  };
  static const _people = {'ali': 'Ali', 'abdelrahman': 'Abdelrahman'};

  Map<String, dynamic>? _flavourRef(String? id) =>
      id == null ? null : {'id': id, 'name': _flavourNames[id] ?? id};

  Map<String, dynamic>? _ownerRef(String? key) =>
      key == null ? null : {'key': key, 'full_name': _people[key] ?? key};

  Map<String, dynamic>? _launchRef(String? id) => id == null
      ? null
      : {
          'id': id,
          'title': 'Carrot Cheesecake launch',
          'kind': 'launch',
          'effective_date': null,
        };

  Map<String, dynamic> _row(_C c) {
    final live = c.pieces.where((p) => p.stage != 'Rejected').toList();
    return {
      'id': c.id,
      'title': _title(c),
      'topic': c.topic,
      'kind': c.kind,
      'month': c.month,
      'flavour': _flavourRef(c.flavour),
      'launch': _launchRef(c.launch),
      'launch_date': null,
      'no_date': c.noDate,
      'status': _status(c),
      'closed': c.closed,
      'owner': _ownerRef(c.owner),
      'drive_folder': c.driveFolder,
      'current_round': c.round,
      'last_activity': c.activity,
      'totals': {
        'pieces': live.length,
        'approved': live
            .where((p) => p.outcome == 'Approved' || p.posted)
            .length,
        'waiting': live.where((p) => p.waiting).length,
        'posted': live.where((p) => p.posted).length,
        'in_ads': live.where((p) => p.inAds).length,
        'not_used': live.where((p) => p.parked != null).length,
        'idea_groups': {
          for (final p in live) p.idea,
        }.whereType<String>().length,
      },
      'cover_thumb': null,
    };
  }

  Map<String, dynamic> _full(_C c) => {
    ..._row(c),
    'note': c.note,
    'shoots': <Map<String, dynamic>>[],
    'rounds': [for (var i = 1; i <= c.round; i++) i],
    'modified': c.activity,
    'pieces': [
      for (final p in c.pieces)
        {
          'id': p.id,
          'title': p.title,
          'format': p.format,
          'flavour': _flavourRef(p.flavour ?? c.flavour),
          'idea_group': p.idea,
          'hook': p.hook,
          'stage': p.stage,
          'use': 'Feed only',
          'parked': p.parked,
          'rejected': null,
          'current_version': {
            'id': '${p.id}-v${p.round}',
            'number': p.round,
            'round': p.round,
            'thumb': null,
            'outcome': p.outcome,
          },
          'waiting': p.waiting,
          'posted': p.posted,
          'in_ads': p.inAds,
          'sell': p.sell == null ? null : {'score': p.sell, 'verdict': 'RUN'},
        },
    ],
  };

  /// The campaign a piece is in, or null.
  _C? _of(String pieceId) {
    for (final c in _all) {
      if (c.pieces.any((p) => p.id == pieceId)) return c;
    }
    return null;
  }

  /// Handles a `campaigns.*` call.
  dynamic handle(String fn, Map<String, dynamic> p) {
    switch (fn) {
      case 'list':
        final state = '${p['state'] ?? 'active'}';
        final kind = p['kind'] as String?;
        final q = '${p['q'] ?? ''}'.trim().toLowerCase();
        final rows = [
          for (final c in _all)
            if ((state == 'all' || (state == 'done' ? c.closed : !c.closed)) &&
                (kind == null || kind.isEmpty || c.kind == kind) &&
                (q.isEmpty || _title(c).toLowerCase().contains(q)))
              c,
        ]..sort((a, b) => b.activity.compareTo(a.activity));
        return {'items': rows.map(_row).toList(), 'next_cursor': null};
      case 'get':
        return _full(_get(p['campaign_id']));
      case 'topics':
        return {'topics': topics, 'kinds': _kinds};
      case 'create':
        _needWrite();
        final topic = '${p['topic'] ?? ''}';
        final kind = '${p['kind'] ?? ''}';
        if (topic.isEmpty || kind.isEmpty) {
          throw const StudioValidation('Pick a topic and a kind.');
        }
        final open = [
          for (final c in _all)
            if (!c.closed && c.topic == topic && c.kind == kind) c,
        ];
        final confirm = p['confirm_new'] == true || p['confirm_new'] == 1;
        if (open.isNotEmpty && !confirm) {
          return {'similar': open.map(_row).toList()};
        }
        _n++;
        final c = _C(
          id: 'CMP-${_n.toString().padLeft(5, '0')}',
          topic: topic,
          kind: kind,
          month: '2026-12-01',
          flavour: p['flavour'] as String?,
          launch: p['launch'] as String?,
          owner: p['owner'] as String?,
          driveFolder: p['drive_folder'] as String?,
          note: p['note'] as String?,
          noDate: kind == 'Launch' || kind == 'Tease',
          activity: '2026-12-21T09:00:00+02:00',
        );
        _all.add(c);
        return _full(c);
      case 'update':
        _needWrite();
        final c = _get(p['campaign_id']);
        final f = Map<String, dynamic>.from((p['fields'] as Map?) ?? const {});
        if (f.containsKey('flavour')) c.flavour = f['flavour'] as String?;
        if (f.containsKey('launch')) c.launch = f['launch'] as String?;
        if (f.containsKey('owner')) c.owner = f['owner'] as String?;
        if (f.containsKey('drive_folder')) {
          c.driveFolder = f['drive_folder'] as String?;
        }
        if (f.containsKey('note')) c.note = f['note'] as String?;
        return _full(c);
      case 'close':
        _needWrite();
        final c = _get(p['campaign_id']);
        c.closed = true;
        if (p['mark_rest_not_used'] == true || p['mark_rest_not_used'] == 1) {
          for (final x in c.pieces) {
            if (!x.posted && !x.inAds && x.stage != 'Rejected') {
              x.parked = 'Campaign closed: not used';
            }
          }
        }
        return _full(c);
      case 'reopen':
        if (role != 'founder') {
          throw const StudioNotPermitted('Only the founder may do this.');
        }
        final c = _get(p['campaign_id']);
        c.closed = false;
        return _full(c);
    }
    throw StudioNotFound('No fake campaigns endpoint $fn', statusCode: 404);
  }

  static const _kinds = [
    'Launch',
    'Tease',
    'Shoot batch',
    'Series season',
    'Seasonal',
    'One-offs',
  ];

  void _needWrite() {
    if (!_canWrite) {
      throw const StudioNotPermitted('Only the founder or Ali may do this.');
    }
  }

  /// Moves a piece into [campaignId] (`pieces.update` with `campaign`).
  void movePiece(String pieceId, String? campaignId) {
    _needWrite();
    if (campaignId == null || campaignId.isEmpty) {
      throw const StudioValidation('Pick a campaign.', field: 'campaign');
    }
    final from = _of(pieceId);
    final to = _get(campaignId);
    if (to.closed) {
      throw const StudioValidation(
        'That campaign is closed.',
        field: 'campaign',
      );
    }
    if (from == to) return;
    _P? piece;
    if (from != null) {
      piece = from.pieces.firstWhere((x) => x.id == pieceId);
      from.pieces.remove(piece);
    }
    piece ??= _P(pieceId, pieceId);
    to.pieces.add(piece);
  }

  Map<String, dynamic>? _pieceFields(String id) {
    final c = _of(id);
    if (c == null) return null;
    final p = c.pieces.firstWhere((x) => x.id == id);
    return {
      'campaign': c.id,
      'campaign_title': _title(c),
      'idea_group': p.idea,
      'hook_no': p.hook,
    };
  }

  bool _isPiece(Map m) =>
      m['id'] is String &&
      m.containsKey('stage') &&
      m.containsKey('format') &&
      m.containsKey('title');

  /// Puts the campaign fields on every piece wire in [v] and, for a list
  /// call with a `campaign` filter, keeps only that campaign's pieces.
  dynamic decorate(String key, Map<String, dynamic> p, dynamic v) {
    const rowLists = {'pieces.library', 'review.queue'};
    final filter = p['campaign'] as String?;
    Object? walk(Object? x) {
      if (x is List) return [for (final e in x) walk(e)];
      if (x is! Map) return x;
      final m = {for (final e in x.entries) e.key as String: walk(e.value)};
      if (_isPiece(m)) {
        final f = _pieceFields(m['id'] as String);
        if (f != null) m.addAll(f);
      }
      return m;
    }

    var out = walk(v);
    if (rowLists.contains(key) &&
        filter != null &&
        out is Map<String, dynamic>) {
      final c = _find(filter);
      final ids = {for (final x in c?.pieces ?? const <_P>[]) x.id};
      out = {
        ...out,
        'items': [
          for (final r in out['items'] as List)
            if (ids.contains(((r as Map)['piece'] as Map)['id'])) r,
        ],
      };
    }
    return out;
  }
}
