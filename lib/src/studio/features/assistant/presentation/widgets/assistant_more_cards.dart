part of 'assistant_draft_cards.dart';

// Phase 2 to 4 draft fields (a part of the draft cards library, so it shares
// the field helpers). Every field is editable; ids and `base_modified` stay in
// the draft untouched and go back as they came.

Map<String, dynamic> _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

AssistantTextField _txt(
  StudioAssistantStrings s,
  Map<String, dynamic> d,
  String key,
  void Function(String, Object?) set, {
  int maxLines = 1,
  TextInputType? type,
  String? label,
}) => AssistantTextField(
  key: ValueKey('f-$key'),
  label: label ?? s.f(key),
  value: _s(d[key]),
  maxLines: maxLines,
  keyboardType: type,
  onChanged: (v) => set(key, v.isEmpty ? null : v),
);

/// A read-only "label / value" block (what the card is about).
class _Info extends StatelessWidget {
  const _Info({super.key, required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    if (value.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: StudioColors.plumMuted,
            ),
          ),
          Text(value, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}

/// `YYYY-MM-DD HH:MM` from what the server sends (`...THH:MM:00`).
String _slot(Object? v) {
  final t = _s(v).replaceFirst('T', ' ');
  return t.length >= 16 ? t.substring(0, 16) : t;
}

class _SlotRow extends StatelessWidget {
  const _SlotRow({required this.d, required this.set});
  final Map<String, dynamic> d;
  final void Function(String, Object?) set;

  static String _today() {
    final n = DateTime.now();
    return '${n.year}-${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final slot = _slot(d['slot_time']);
    final date = slot.length >= 10 ? slot.substring(0, 10) : '';
    final time = slot.length >= 16 ? slot.substring(11, 16) : '';
    void write(String dt, String tm) => set(
      'slot_time',
      dt.isEmpty ? null : '$dt ${tm.isEmpty ? '09:00' : tm}',
    );
    return _DateTimeRow(
      keyPrefix: 'slot',
      dateLabel: s.f('slot_time'),
      timeLabel: s.studioAssistantFieldDueTime,
      date: date,
      time: time,
      onDate: (v) => write(v ?? '', time),
      onTime: (v) => write(date.isEmpty ? _today() : date, v ?? ''),
    );
  }
}

Widget _pieceRow(
  BuildContext context,
  StudioAssistantStrings s,
  AssistantLookups lookups,
  Map<String, dynamic> d,
  DraftChanged onChanged, {
  bool touchBase = false,
}) => AssistantPickRow(
  key: const ValueKey('f-piece'),
  label: s.studioAssistantFieldPiece,
  value: _s(d['piece_title']).isNotEmpty
      ? _s(d['piece_title'])
      : _s(d['piece_id']),
  onTap: () async {
    final r = await showAssistantPicker(
      context,
      title: s.studioAssistantFieldPiece,
      allowNone: false,
      loader: (q) => lookups.pieces(q: q),
    );
    final c = r?.choice;
    if (c != null) {
      onChanged({
        ...d,
        'piece_id': c.id,
        'piece_title': c.name,
        'from_stage': c.sub ?? d['from_stage'],
        // Another piece: never send the old piece's `base_modified`.
        if (touchBase) 'base_modified': _baseModified(c.modified),
      });
    }
  },
);

Widget _dueRow(
  BuildContext context,
  StudioAssistantStrings s,
  Map<String, dynamic> d,
  void Function(String, Object?) set,
) => AssistantPickRow(
  key: const ValueKey('f-due_date'),
  label: s.studioAssistantFieldDue,
  value: _s(d['due_date']),
  icon: Icons.calendar_today_outlined,
  onClear: () => set('due_date', null),
  onTap: () async {
    final v = await pickAssistantDate(context, _s(d['due_date']));
    if (v != null) set('due_date', v);
  },
);

// ── Phase 2 ─────────────────────────────────────────────────────────────────

class _PieceNewFields extends StatelessWidget {
  const _PieceNewFields({
    required this.d,
    required this.boot,
    required this.set,
  });
  final Map<String, dynamic> d;
  final StudioAssistantBootstrap boot;
  final void Function(String, Object?) set;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final ids = [for (final f in (d['flavour_ids'] as List? ?? const [])) '$f'];
    final names = [
      for (final id in ids)
        boot.flavours.where((f) => f.id == id).map((f) => f.name).firstOrNull ??
            id,
    ];
    return Column(
      children: [
        _txt(s, d, 'title', set, label: s.studioAssistantFieldTitle),
        _txt(s, d, 'title_ar', set, label: s.studioAssistantFieldTitleAr),
        _ChoiceChips(
          label: s.studioAssistantFieldFormat,
          options: _formats,
          value: _s(d['format']).isEmpty ? null : _s(d['format']),
          onPick: (v) => set('format', v),
        ),
        if (boot.flavours.isNotEmpty)
          AssistantPickRow(
            key: const ValueKey('f-flavours'),
            label: s.studioAssistantFieldFlavours,
            value: names.join(', '),
            onTap: () async {
              final r = await showAssistantMultiPicker(
                context,
                title: s.studioAssistantFieldFlavours,
                all: boot.flavours,
                selected: ids,
              );
              if (r != null) set('flavour_ids', r);
            },
          ),
        _PersonRow(
          key: const ValueKey('f-assignee'),
          label: s.studioAssistantFieldAssignee,
          boot: boot,
          value: _s(d['assignee']),
          onPick: (v) => set('assignee', v),
        ),
        _dueRow(context, s, d, set),
        _txt(s, d, 'note', set, maxLines: 3),
        for (final k in const ['use', 'persona', 'situation', 'layer', 'route'])
          _txt(s, d, k, set),
      ],
    );
  }
}

class _PieceEditFields extends StatelessWidget {
  const _PieceEditFields({
    required this.d,
    required this.boot,
    required this.lookups,
    required this.onChanged,
    required this.set,
  });
  final Map<String, dynamic> d;
  final StudioAssistantBootstrap boot;
  final AssistantLookups lookups;
  final DraftChanged onChanged;
  final void Function(String, Object?) set;

  static const _ops = ['update', 'assign', 'park', 'unpark'];
  static const _editable = [
    'title',
    'title_ar',
    'use',
    'persona',
    'situation',
    'layer',
    'route',
    'due_date',
    'note',
    'why',
  ];

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final op = _s(d['op']).isEmpty ? 'update' : _s(d['op']);
    final fields = _map(d['fields']);
    void setField(String k, String v) => onChanged({
      ...d,
      'fields': {...fields, k: v.isEmpty ? null : v},
    });
    String label(String k) => switch (k) {
      'title' => s.studioAssistantFieldTitle,
      'title_ar' => s.studioAssistantFieldTitleAr,
      'due_date' => s.studioAssistantFieldDue,
      _ => s.f(k),
    };
    return Column(
      children: [
        _pieceRow(context, s, lookups, d, onChanged, touchBase: true),
        _ChoiceChips(
          label: s.studioAssistantOpsLabel,
          options: _ops,
          labels: {for (final o in _ops) o: s.op(o)},
          value: op,
          onPick: (v) => set('op', v ?? op),
        ),
        if (op == 'update')
          for (final k in _editable)
            AssistantTextField(
              key: ValueKey('fields-$k'),
              label: label(k),
              value: _s(fields[k]),
              onChanged: (v) => setField(k, v),
            ),
        if (op == 'assign') ...[
          _PersonRow(
            key: const ValueKey('f-assignee'),
            label: s.studioAssistantFieldAssignee,
            boot: boot,
            value: _s(d['assignee']),
            onPick: (v) => set('assignee', v),
          ),
          _dueRow(context, s, d, set),
        ],
        if (op == 'park') _txt(s, d, 'reason', set, maxLines: 2),
      ],
    );
  }
}

const _stages = ['Idea', 'Script', 'To shoot', 'To edit', 'In review'];

class _PieceMoveFields extends StatelessWidget {
  const _PieceMoveFields({
    required this.d,
    required this.lookups,
    required this.onChanged,
    required this.set,
  });
  final Map<String, dynamic> d;
  final AssistantLookups lookups;
  final DraftChanged onChanged;
  final void Function(String, Object?) set;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    return Column(
      children: [
        _pieceRow(context, s, lookups, d, onChanged, touchBase: true),
        _Info(label: s.f('from_stage'), value: _s(d['from_stage'])),
        _ChoiceChips(
          label: s.f('to'),
          options: _stages,
          value: _s(d['to']).isEmpty ? null : _s(d['to']),
          onPick: (v) => set('to', v),
        ),
        _txt(s, d, 'reason', set, maxLines: 2),
      ],
    );
  }
}

class _PostFields extends StatelessWidget {
  const _PostFields({
    required this.kind,
    required this.d,
    required this.boot,
    required this.lookups,
    required this.onChanged,
    required this.set,
  });
  final String kind;
  final Map<String, dynamic> d;
  final StudioAssistantBootstrap boot;
  final AssistantLookups lookups;
  final DraftChanged onChanged;
  final void Function(String, Object?) set;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    return Column(
      children: [
        _Info(
          key: const ValueKey('f-post'),
          label: s.f('post'),
          value: _s(d['post_title']).isNotEmpty
              ? _s(d['post_title'])
              : _s(d['post_id']),
        ),
        if (kind == StudioAssistantKind.postPlan) ...[
          _pieceRow(context, s, lookups, d, onChanged),
          _txt(s, d, 'channel', set),
          _SlotRow(d: d, set: set),
          _txt(s, d, 'caption', set, maxLines: 4),
          _txt(s, d, 'posting_mode', set),
          _PersonRow(
            key: const ValueKey('f-assignee'),
            label: s.studioAssistantFieldAssignee,
            boot: boot,
            value: _s(d['assignee']),
            onPick: (v) => set('assignee', v),
          ),
        ],
        if (kind == StudioAssistantKind.postMove) ...[
          _Info(label: s.f('from_slot'), value: _slot(d['from_slot'])),
          _SlotRow(d: d, set: set),
        ],
        if (kind == StudioAssistantKind.postWont)
          _txt(s, d, 'reason', set, maxLines: 2),
        if (kind == StudioAssistantKind.postPosted)
          _txt(s, d, 'link', set, type: TextInputType.url),
      ],
    );
  }
}

const _numberKeys = [
  'views',
  'reach',
  'sends',
  'shares',
  'likes',
  'comments_count',
  'saves',
  'hold3_pct',
  'avg_watch_s',
  'reel_len_s',
];

/// Results typed from a screenshot: the picture above EVERY number, each one
/// in its own highlighted box, so none is confirmed unseen.
class _ResultsFields extends StatelessWidget {
  const _ResultsFields({
    required this.d,
    required this.photo,
    required this.onChanged,
  });
  final Map<String, dynamic> d;
  final Uint8List? photo;
  final DraftChanged onChanged;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final nums = _map(d['numbers']);
    final fromPhoto = d['from_photo'] == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Info(
          key: const ValueKey('f-post'),
          label: s.f('post'),
          value: _s(d['post_title']).isNotEmpty
              ? _s(d['post_title'])
              : _s(d['post_id']),
        ),
        if (fromPhoto)
          Container(
            key: const ValueKey('results-check'),
            margin: const EdgeInsets.only(bottom: StudioSpacing.sm),
            padding: const EdgeInsets.all(StudioSpacing.sm),
            decoration: BoxDecoration(
              color: StudioColors.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(StudioRadii.sm),
            ),
            child: Text(s.studioAssistantCheckNumbers),
          ),
        if (photo != null)
          Padding(
            padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(
                photo!,
                key: const ValueKey('results-photo'),
                height: 160,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const SizedBox(height: 40),
              ),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final k in _numberKeys)
              SizedBox(
                width: 150,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: fromPhoto
                        ? StudioColors.softBlush.withValues(alpha: 0.4)
                        : null,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: AssistantTextField(
                    key: ValueKey('num-$k'),
                    label: s.f(k),
                    value: _s(nums[k]),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (v) => onChanged({
                      ...d,
                      'numbers': {...nums, k: num.tryParse(v.trim())},
                    }),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ShotsEditor extends StatelessWidget {
  const _ShotsEditor({
    required this.shots,
    required this.onChanged,
    this.keyPrefix = 'shot',
    this.label,
    this.locked,
  });

  /// Shots already posted (read-only, not removable).
  final bool Function(int index)? locked;
  final List<Map<String, dynamic>> shots;
  final void Function(List<Map<String, dynamic>>) onChanged;
  final String keyPrefix;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    void edit(int i, Map<String, dynamic> x) => onChanged([
      for (var k = 0; k < shots.length; k++) k == i ? x : shots[k],
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${label ?? s.studioAssistantFieldShots} (${shots.length})',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < shots.length; i++)
          _Locked(
            locked: locked?.call(i) ?? false,
            child: Row(
              key: ValueKey('$keyPrefix-$i'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    children: [
                      AssistantTextField(
                        key: ValueKey('$keyPrefix-$i-what'),
                        label: '${s.studioAssistantFieldShotWhat} ${i + 1}',
                        value: _s(shots[i]['what']),
                        maxLines: 2,
                        onChanged: (v) => edit(i, {...shots[i], 'what': v}),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: AssistantTextField(
                              key: ValueKey('$keyPrefix-$i-setup'),
                              label: s.studioAssistantFieldShotSetup,
                              value: _s(shots[i]['setup']),
                              onChanged: (v) =>
                                  edit(i, {...shots[i], 'setup': v}),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 96,
                            child: AssistantTextField(
                              key: ValueKey('$keyPrefix-$i-len'),
                              label: s.studioAssistantFieldShotSeconds,
                              value: shots[i]['len_s'] == null
                                  ? ''
                                  : _s(
                                      shots[i]['len_s'],
                                    ).replaceAll(RegExp(r'\.0$'), ''),
                              keyboardType: TextInputType.number,
                              onChanged: (v) => edit(i, {
                                ...shots[i],
                                'len_s': double.tryParse(v.trim()),
                              }),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: ValueKey('$keyPrefix-$i-remove'),
                  tooltip: s.studioAssistantRemove,
                  icon: const Icon(Icons.close),
                  onPressed: () => onChanged([
                    for (var k = 0; k < shots.length; k++)
                      if (k != i) shots[k],
                  ]),
                ),
              ],
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: ValueKey('$keyPrefix-add'),
            icon: const Icon(Icons.add, size: 18),
            label: Text(s.studioAssistantAddShot),
            onPressed: () => onChanged([
              ...shots,
              {'what': ''},
            ]),
          ),
        ),
      ],
    );
  }
}

class _ShootEditFields extends StatelessWidget {
  const _ShootEditFields({
    required this.posted,
    required this.d,
    required this.boot,
    required this.onChanged,
    required this.set,
  });
  final Map<String, dynamic> d;
  final StudioAssistantBootstrap boot;
  final DraftChanged onChanged;
  final void Function(String, Object?) set;
  final List<({String endpoint, String id, String label})> posted;

  static const _keys = [
    'title',
    'shoot_date',
    'shoot_time',
    'status',
    'place',
    'people',
    'kit',
    'notes',
  ];

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final fields = _map(d['fields']);
    void setField(String k, String v) => onChanged({
      ...d,
      'fields': {...fields, k: v.isEmpty ? null : v},
    });
    final edit = _map(d['edit_shot']);
    String label(String k) => switch (k) {
      'title' => s.studioAssistantFieldTitle,
      'shoot_date' => s.studioAssistantFieldDate,
      'shoot_time' => s.studioAssistantFieldDueTime,
      'place' => s.studioAssistantFieldPlace,
      'people' => s.studioAssistantFieldPeople,
      'kit' => s.studioAssistantFieldKit,
      'notes' => s.studioAssistantFieldNotes,
      _ => s.f(k),
    };
    return Column(
      children: [
        _Info(
          key: const ValueKey('f-shoot'),
          label: s.studioAssistantFieldShoot,
          value: _s(d['shoot_title']).isNotEmpty
              ? _s(d['shoot_title'])
              : _s(d['shoot_id']),
        ),
        for (final k in _keys)
          _Locked(
            locked: posted.any((p) => p.endpoint.contains('shoots.update')),
            child: AssistantTextField(
              key: ValueKey('fields-$k'),
              label: label(k),
              value: _s(fields[k]),
              maxLines: k == 'notes' ? 3 : 1,
              onChanged: (v) => setField(k, v),
            ),
          ),
        _PersonRow(
          key: const ValueKey('f-lead'),
          label: s.studioAssistantFieldLead,
          boot: boot,
          value: _s(d['assignee']),
          onPick: (v) => set('assignee', v),
        ),
        if (edit.isNotEmpty)
          _Locked(
            locked: _postedHas(posted, 'shot_set', _s(edit['what'])),
            child: AssistantTextField(
              key: const ValueKey('edit-shot-what'),
              label: '${s.f('edit_shot')}: ${_s(edit['was'])}',
              value: _s(edit['what']),
              maxLines: 2,
              onChanged: (v) => onChanged({
                ...d,
                'edit_shot': {...edit, 'what': v},
              }),
            ),
          ),
        _ShotsEditor(
          shots: _list(d['new_shots']),
          locked: (i) => _postedHas(
            posted,
            'shot_set',
            _s(_list(d['new_shots'])[i]['what']),
          ),
          label: s.f('new_shots'),
          keyPrefix: 'newshot',
          onChanged: (n) => set('new_shots', n),
        ),
      ],
    );
  }
}

// ── Phase 3 (Founder) ───────────────────────────────────────────────────────

/// The cut the Founder is about to decide on: thumbnail, video link and the
/// review state as it stood when the card was made.
class _VersionPreview extends StatelessWidget {
  const _VersionPreview({required this.d});
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final theme = Theme.of(context);
    final thumb = _s(d['thumb']);
    final video = _s(d['video_url']);
    final state = s.studioAssistantReviewState(_s(d['review_state']));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Info(
          key: const ValueKey('f-piece'),
          label: s.studioAssistantFieldPiece,
          value: [
            _s(d['piece_title']),
            if (_s(d['stage']).isNotEmpty) _s(d['stage']),
          ].where((e) => e.isNotEmpty).join(' · '),
        ),
        if (thumb.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                thumb,
                key: const ValueKey('version-thumb'),
                height: 180,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox(
                  height: 60,
                  child: Center(child: Icon(Icons.image_outlined)),
                ),
              ),
            ),
          ),
        if (video.isNotEmpty)
          TextButton.icon(
            key: const ValueKey('version-video'),
            icon: const Icon(Icons.play_circle_outline),
            label: Text(s.studioAssistantOpenVideo),
            onPressed: () {
              final u = Uri.tryParse(video);
              if (u != null && (u.scheme == 'http' || u.scheme == 'https')) {
                launchUrl(u, mode: LaunchMode.externalApplication);
              }
            },
          ),
        if (state.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
            child: Chip(
              key: const ValueKey('review-state'),
              label: Text(state),
              backgroundColor: _s(d['review_state']) == 'waiting'
                  ? StudioColors.softBlush
                  : StudioColors.warning.withValues(alpha: 0.18),
            ),
          ),
        if (_s(d['review_reason']).isNotEmpty)
          Text(_s(d['review_reason']), style: theme.textTheme.bodySmall),
      ],
    );
  }
}

class _DecideFields extends StatelessWidget {
  const _DecideFields({required this.d, required this.set});
  final Map<String, dynamic> d;
  final void Function(String, Object?) set;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final options = _list(d['options']);
    final isText = _s(d['answer_kind']) == 'Text';
    final chosen = int.tryParse(_s(d['option_index']));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Info(
          key: const ValueKey('f-question'),
          label: s.f('question'),
          value: _s(d['question']),
        ),
        if (isText)
          _txt(s, d, 'text', set, maxLines: 4)
        else
          RadioGroup<int>(
            groupValue: chosen,
            onChanged: (v) => set('option_index', v),
            child: Column(
              children: [
                for (final o in options)
                  if (int.tryParse(_s(o['index'])) != null)
                    RadioListTile<int>(
                      key: ValueKey('option-${o['index']}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: int.parse(_s(o['index'])),
                      title: Text(_s(o['label'])),
                      subtitle: o['recommended'] == true
                          ? Row(
                              key: ValueKey('recommended-${o['index']}'),
                              children: [
                                const Icon(
                                  Icons.star,
                                  size: 14,
                                  color: StudioColors.jarzGold,
                                ),
                                const SizedBox(width: 4),
                                Text(s.studioAssistantRecommended),
                              ],
                            )
                          : null,
                    ),
              ],
            ),
          ),
        _txt(s, d, 'note', set, maxLines: 2),
      ],
    );
  }
}

class _PaidFields extends StatelessWidget {
  const _PaidFields({required this.d, required this.set});
  final Map<String, dynamic> d;
  final void Function(String, Object?) set;

  static const _ops = ['queue_add', 'queue_remove', 'set_state'];

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final op = _s(d['op']);
    return Column(
      children: [
        _ChoiceChips(
          label: s.studioAssistantOpsLabel,
          options: _ops,
          labels: {for (final o in _ops) o: s.op(o)},
          value: op.isEmpty ? null : op,
          onPick: (v) => set('op', v),
        ),
        if (_s(d['thumb']).isNotEmpty || _s(d['review_state']).isNotEmpty)
          _VersionPreview(d: d),
        _Info(
          label: s.f('ad_title'),
          value: _s(d['ad_title']).isNotEmpty
              ? _s(d['ad_title'])
              : _s(d['ad_id']),
        ),
        if (op == 'set_state') _txt(s, d, 'state', set),
        if (op == 'queue_add') _txt(s, d, 'round_code', set),
        _txt(s, d, 'note', set, maxLines: 2),
      ],
    );
  }
}

// ── Phase 4 (creative) ──────────────────────────────────────────────────────

class _CaptionFields extends StatelessWidget {
  const _CaptionFields({
    required this.d,
    required this.set,
    required this.onChanged,
  });
  final Map<String, dynamic> d;
  final void Function(String, Object?) set;
  final DraftChanged onChanged;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final options = _list(d['options']);
    final caption = _s(d['caption']);
    int? selected;
    for (var i = 0; i < options.length; i++) {
      if (_s(options[i]['text']) == caption) selected = i;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Info(
          key: const ValueKey('f-post'),
          label: s.f('post'),
          value: [
            _s(d['post_title']),
            _s(d['piece_title']),
          ].where((e) => e.isNotEmpty).join(' · '),
        ),
        if (_s(d['caption_lang']).isNotEmpty)
          _Info(
            key: const ValueKey('f-caption-lang'),
            label: s.f('caption_lang'),
            value: _s(d['caption_lang']),
          ),
        if (options.isNotEmpty) ...[
          Text(
            s.studioAssistantPickOption,
            style: Theme.of(context).textTheme.labelLarge,
          ),
          RadioGroup<int>(
            groupValue: selected,
            onChanged: (i) {
              if (i == null) return;
              onChanged({
                ...d,
                'caption': _s(options[i]['text']),
                'claims_used': options[i]['claims'] ?? const [],
              });
            },
            child: Column(
              children: [
                for (var i = 0; i < options.length; i++)
                  RadioListTile<int>(
                    key: ValueKey('caption-option-$i'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: i,
                    title: Text(_s(options[i]['text'])),
                    subtitle:
                        (options[i]['claims'] is List &&
                            (options[i]['claims'] as List).isNotEmpty)
                        ? Text(
                            '${s.studioAssistantClaims}: '
                            '${(options[i]['claims'] as List).join(', ')}',
                          )
                        : null,
                  ),
              ],
            ),
          ),
        ],
        AssistantTextField(
          key: const ValueKey('f-caption'),
          label: s.studioAssistantCaptionEdit,
          value: caption,
          maxLines: 6,
          onChanged: (v) => set('caption', v),
        ),
      ],
    );
  }
}

class _ScriptFields extends StatelessWidget {
  const _ScriptFields({required this.d, required this.onChanged});
  final Map<String, dynamic> d;
  final DraftChanged onChanged;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final script = _map(d['script']);
    final existing = _map(d['existing']);
    void setS(String k, String v) => onChanged({
      ...d,
      'script': {...script, k: v},
    });
    final screenKey = script.containsKey('screen_en')
        ? 'screen_en'
        : 'screen_ar';
    return Column(
      children: [
        _Info(
          key: const ValueKey('f-piece'),
          label: s.studioAssistantFieldPiece,
          value: _s(d['piece_title']),
        ),
        if (existing.isNotEmpty)
          _Info(
            key: const ValueKey('script-existing'),
            label: s.f('existing'),
            value: [
              _s(existing['opening']),
              _s(existing['block']),
            ].where((e) => e.isNotEmpty).join('\n'),
          ),
        for (final (k, lines) in [
          ('opening', 2),
          ('block', 8),
          (screenKey, 2),
          ('length', 1),
          ('notes', 2),
        ])
          AssistantTextField(
            key: ValueKey('script-$k'),
            label: k == 'notes' ? s.studioAssistantFieldNotes : s.f(k),
            value: _s(script[k]),
            maxLines: lines,
            onChanged: (v) => setS(k, v),
          ),
      ],
    );
  }
}

class _ShotListRefFields extends StatelessWidget {
  const _ShotListRefFields({
    required this.d,
    required this.onChanged,
    required this.posted,
  });
  final List<({String endpoint, String id, String label})> posted;
  final Map<String, dynamic> d;
  final DraftChanged onChanged;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final ref = _map(d['reference']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Info(
          key: const ValueKey('f-shoot'),
          label: s.studioAssistantFieldShoot,
          value: _s(d['shoot_title']),
        ),
        _Info(
          key: const ValueKey('f-reference'),
          label: s.f('reference'),
          value: [
            _s(ref['title']),
            _s(ref['brand']),
          ].where((e) => e.isNotEmpty).join(' · '),
        ),
        _ShotsEditor(
          shots: _list(d['shots']),
          locked: (i) =>
              _postedHas(posted, 'shot_set', _s(_list(d['shots'])[i]['what'])),
          onChanged: (n) => onChanged({...d, 'shots': n}),
        ),
      ],
    );
  }
}
