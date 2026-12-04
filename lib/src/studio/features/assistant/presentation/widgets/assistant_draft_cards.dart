import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/studio_tokens.dart';
import '../../data/assistant_lookups.dart';
import '../../data/assistant_models.dart';
import '../../state/assistant_notifier.dart';
import '../assistant_strings.dart';
import 'assistant_mode_sheet.dart';
import 'assistant_pickers.dart';

part 'assistant_more_cards.dart';

/// Cards whose second-confirm dialog is open (a double tap opens one).
final _dialogsOpen = <String>{};

typedef DraftChanged = void Function(Map<String, dynamic> draft);

String _s(Object? v) => v?.toString() ?? '';

String _norm(String t) => t.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Is a step with this [text] already posted by [endpoint]? The server cuts
/// the step label to 80 characters, so both sides are normalised and cut the
/// same way before they are compared.
bool _postedHas(
  List<({String endpoint, String id, String label})> posted,
  String endpoint,
  String text,
) {
  String cut(String t) {
    final n = _norm(t);
    // Cut at 80, then trim: a cut can leave a trailing space.
    return (n.length > 80 ? n.substring(0, 80) : n).trim();
  }

  final want = cut(text);
  return want.isNotEmpty &&
      posted.any((p) => p.endpoint.contains(endpoint) && cut(p.label) == want);
}

/// `YYYY-MM-DD HH:MM:SS` from the ISO time a record carries (what
/// `base_modified` holds).
String? _baseModified(String? iso) {
  final t = (iso ?? '').replaceFirst('T', ' ');
  return t.length >= 19 ? t.substring(0, 19) : (t.isEmpty ? null : t);
}

List<Map<String, dynamic>> _list(Object? v) => v is List
    ? [
        for (final e in v)
          if (e is Map) Map<String, dynamic>.from(e),
      ]
    : <Map<String, dynamic>>[];

const _formats = ['reel', 'trial', 'static', 'carousel', 'story'];
const _mediaTypes = ['static', 'reel', 'carousel'];

/// One draft card: the server's one-line summary, its warnings and question,
/// the editable fields of the kind, the failure (with the server's words) and
/// Confirm / Discard. Every phase 1 kind has its fields below.
class StudioDraftCard extends ConsumerWidget {
  const StudioDraftCard({
    super.key,
    required this.card,
    required this.boot,
    this.locked = false,
    required this.onChanged,
    required this.onConfirm,
    required this.onDiscard,
    required this.onFollowUp,
  });

  final AssistantCard card;

  /// Another request is in flight (a send, a recording): every control waits.
  final bool locked;
  final StudioAssistantBootstrap boot;
  final DraftChanged onChanged;

  /// [twice] is true when the Founder passed the second confirm dialog.
  final void Function(bool twice) onConfirm;
  final VoidCallback onDiscard;
  final void Function(String text) onFollowUp;

  bool get _needsSecond =>
      boot.needsSecondConfirm(card.kind) ||
      card.draft?['second_confirm'] == true;

  Future<void> _confirm(BuildContext context) async {
    if (!_needsSecond) {
      onConfirm(false);
      return;
    }
    // One dialog per card: a second tap while it is opening does nothing.
    if (!_dialogsOpen.add(card.request)) return;
    final s = StudioAssistantStrings.of(context);
    final bool? yes;
    try {
      yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const ValueKey('second-confirm'),
          title: Text(s.studioAssistantSecondTitle),
          content: Text(
            '${s.kindLabel(card.kind)}\n\n${s.studioAssistantSecondBody}',
          ),
          actions: [
            TextButton(
              key: const ValueKey('second-cancel'),
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.studioAssistantCancel),
            ),
            FilledButton(
              key: const ValueKey('second-yes'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(s.studioAssistantSecondYes),
            ),
          ],
        ),
      );
    } finally {
      _dialogsOpen.remove(card.request);
    }
    if (yes == true) onConfirm(true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = StudioAssistantStrings.of(context);
    final theme = Theme.of(context);
    final r = card.result;
    final busy = card.isBusy || locked;
    final draft = card.draft ?? const <String, dynamic>{};
    final uploading =
        card.status == AssistantCardStatus.confirming &&
        card.kind == StudioAssistantKind.reference &&
        draft['has_screenshot'] == true &&
        _s(draft['image_media_id']).isEmpty;
    return Card(
      key: ValueKey('draft-card-${card.request}'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(StudioSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  studioAssistantKindIcon(card.kind),
                  size: 20,
                  color: StudioColors.deepPlum,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.kindLabel(card.kind),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            if ((r.say ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(r.say!, style: theme.textTheme.bodyMedium),
              ),
            for (final w in r.warnings)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: StudioColors.warning,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        w,
                        key: const ValueKey('draft-warning'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: StudioColors.warning,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if ((r.askBack ?? '').isNotEmpty)
              _AskBack(
                question: r.askBack!,
                enabled: !busy,
                onReply: onFollowUp,
              ),
            const SizedBox(height: StudioSpacing.md),
            if (r.posted.isNotEmpty)
              Padding(
                key: const ValueKey('draft-posted'),
                padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final p in r.posted)
                      Row(
                        children: [
                          const Icon(
                            Icons.check_circle,
                            size: 16,
                            color: StudioColors.success,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '${s.studioAssistantDone} · ${p.label}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            AbsorbPointer(absorbing: busy, child: _body(context, ref, draft)),
            if (card.error != null)
              Container(
                key: const ValueKey('draft-error'),
                margin: const EdgeInsets.only(bottom: StudioSpacing.sm),
                padding: const EdgeInsets.all(StudioSpacing.sm),
                decoration: BoxDecoration(
                  color: StudioColors.danger.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(StudioRadii.sm),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 18,
                      color: StudioColors.danger,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.errorText(card.error)),
                          if (r.errorCode == 'STALE' && card.error == r.error)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                s.studioAssistantStaleHint,
                                key: const ValueKey('stale-hint'),
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (uploading)
              Padding(
                padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
                child: Row(
                  key: const ValueKey('draft-uploading'),
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                    Text(s.studioAssistantUploading),
                  ],
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (r.posted.isEmpty) ...[
                  TextButton(
                    key: const ValueKey('draft-discard'),
                    onPressed: busy ? null : onDiscard,
                    child: Text(s.studioAssistantDiscard),
                  ),
                  const SizedBox(width: 8),
                ],
                FilledButton(
                  key: const ValueKey('draft-confirm'),
                  onPressed: busy ? null : () => _confirm(context),
                  child: card.isBusy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          card.error != null
                              ? s.studioAssistantTryAgain
                              : card.kind == StudioAssistantKind.approve
                              ? s.studioAssistantApproveAction
                              : card.kind == StudioAssistantKind.sendBack
                              ? s.studioAssistantSendBackAction
                              : s.studioAssistantConfirm,
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext ctx, WidgetRef ref, Map<String, dynamic> d) {
    void set(String key, Object? v) => onChanged({...d, key: v});
    final lookups = ref.read(assistantLookupsProvider);
    return switch (card.kind) {
      StudioAssistantKind.idea => _IdeaFields(d: d, boot: boot, set: set),
      StudioAssistantKind.task => _TaskFields(
        posted: card.result.posted,
        d: d,
        boot: boot,
        lookups: lookups,
        onChanged: onChanged,
      ),
      StudioAssistantKind.taskDone => _TaskDoneFields(
        d: d,
        lookups: lookups,
        onChanged: onChanged,
      ),
      StudioAssistantKind.shoot => _ShootFields(
        posted: card.result.posted,
        d: d,
        boot: boot,
        onChanged: onChanged,
        set: set,
      ),
      StudioAssistantKind.shotNote => _ShotNoteFields(
        d: d,
        lookups: lookups,
        onChanged: onChanged,
      ),
      StudioAssistantKind.comment => _CommentFields(
        d: d,
        lookups: lookups,
        onChanged: onChanged,
      ),
      StudioAssistantKind.reference => _ReferenceFields(
        d: d,
        set: set,
        hasPhoto: card.photos.isNotEmpty,
      ),
      StudioAssistantKind.pieceNew => _PieceNewFields(
        d: d,
        boot: boot,
        set: set,
      ),
      StudioAssistantKind.pieceEdit => _PieceEditFields(
        d: d,
        boot: boot,
        lookups: lookups,
        onChanged: onChanged,
        set: set,
      ),
      StudioAssistantKind.pieceMove => _PieceMoveFields(
        d: d,
        lookups: lookups,
        onChanged: onChanged,
        set: set,
      ),
      StudioAssistantKind.postPlan ||
      StudioAssistantKind.postMove ||
      StudioAssistantKind.postWont ||
      StudioAssistantKind.postPosted => _PostFields(
        kind: card.kind,
        d: d,
        boot: boot,
        lookups: lookups,
        onChanged: onChanged,
        set: set,
      ),
      StudioAssistantKind.resultsRead => _ResultsFields(
        d: d,
        photo: card.photos.isEmpty ? null : card.photos.first.bytes,
        onChanged: onChanged,
      ),
      StudioAssistantKind.shootEdit => _ShootEditFields(
        posted: card.result.posted,
        d: d,
        boot: boot,
        onChanged: onChanged,
        set: set,
      ),
      StudioAssistantKind.approve || StudioAssistantKind.sendBack => Column(
        children: [
          _VersionPreview(d: d),
          if (card.kind == StudioAssistantKind.sendBack)
            _txt(StudioAssistantStrings.of(ctx), d, 'reason', set, maxLines: 3),
        ],
      ),
      StudioAssistantKind.decide => _DecideFields(d: d, set: set),
      StudioAssistantKind.ideaKeep => Column(
        children: [
          _Info(
            key: const ValueKey('f-idea'),
            label: StudioAssistantStrings.of(ctx).f('idea'),
            value: _s(d['idea_title']),
          ),
          _PersonRow(
            key: const ValueKey('f-assignee'),
            label: StudioAssistantStrings.of(ctx).studioAssistantFieldAssignee,
            boot: boot,
            value: _s(d['assignee']),
            onPick: (v) => set('assignee', v),
          ),
        ],
      ),
      StudioAssistantKind.ideaDrop => Column(
        children: [
          _Info(
            key: const ValueKey('f-idea'),
            label: StudioAssistantStrings.of(ctx).f('idea'),
            value: _s(d['idea_title']),
          ),
          _txt(StudioAssistantStrings.of(ctx), d, 'reason', set, maxLines: 2),
        ],
      ),
      StudioAssistantKind.paid => _PaidFields(d: d, set: set),
      StudioAssistantKind.caption => _CaptionFields(
        d: d,
        set: set,
        onChanged: onChanged,
      ),
      StudioAssistantKind.script => _ScriptFields(d: d, onChanged: onChanged),
      StudioAssistantKind.shotListFromRef => _ShotListRefFields(
        posted: card.result.posted,
        d: d,
        onChanged: onChanged,
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

class _AskBack extends StatefulWidget {
  const _AskBack({
    required this.question,
    required this.enabled,
    required this.onReply,
  });
  final String question;
  final bool enabled;
  final void Function(String) onReply;

  @override
  State<_AskBack> createState() => _AskBackState();
}

class _AskBackState extends State<_AskBack> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    return Container(
      key: const ValueKey('draft-ask-back'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(StudioSpacing.sm),
      decoration: BoxDecoration(
        color: StudioColors.softBlush.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(StudioRadii.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.question,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('ask-back-field'),
                  controller: _c,
                  enabled: widget.enabled,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: s.studioAssistantAskBackReply,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('ask-back-send'),
                tooltip: s.studioAssistantSend,
                icon: const Icon(Icons.send),
                onPressed: widget.enabled
                    ? () {
                        final t = _c.text.trim();
                        if (t.isEmpty) return;
                        _c.clear();
                        widget.onReply(t);
                      }
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Shared field helpers ────────────────────────────────────────────────────

String _personName(StudioAssistantBootstrap boot, String? key) {
  if (key == null || key.isEmpty) return '';
  for (final p in boot.people) {
    if (p.id == key) return p.name;
  }
  return key;
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.label,
    required this.boot,
    required this.value,
    required this.onPick,
  });
  final String label;
  final StudioAssistantBootstrap boot;
  final String? value;
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    return AssistantPickRow(
      label: label,
      value: _personName(boot, value),
      onClear: () => onPick(null),
      onTap: () async {
        final r = await showAssistantPicker(
          context,
          title: label,
          searchable: false,
          loader: localLoader([
            if (boot.meKey != null)
              AssistantChoice(
                boot.meKey!,
                '${s.studioAssistantMe} (${boot.meName ?? boot.meKey})',
              ),
            for (final p in boot.people)
              if (p.id != boot.meKey) p,
          ]),
        );
        if (r != null) onPick(r.choice?.id);
      },
    );
  }
}

class _DateTimeRow extends StatelessWidget {
  const _DateTimeRow({
    required this.dateLabel,
    required this.timeLabel,
    required this.date,
    required this.time,
    required this.onDate,
    required this.onTime,
    this.keyPrefix = 'dt',
  });
  final String dateLabel;
  final String timeLabel;
  final String? date;
  final String? time;
  final ValueChanged<String?> onDate;
  final ValueChanged<String?> onTime;
  final String keyPrefix;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        flex: 3,
        child: AssistantPickRow(
          key: ValueKey('$keyPrefix-date'),
          label: dateLabel,
          value: date,
          icon: Icons.calendar_today_outlined,
          onClear: () => onDate(null),
          onTap: () async {
            final v = await pickAssistantDate(context, date);
            if (v != null) onDate(v);
          },
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        flex: 2,
        child: AssistantPickRow(
          key: ValueKey('$keyPrefix-time'),
          label: timeLabel,
          value: time,
          icon: Icons.schedule,
          onClear: () => onTime(null),
          onTap: () async {
            final v = await pickAssistantTime(context, time);
            if (v != null) onTime(v);
          },
        ),
      ),
    ],
  );
}

class _ChoiceChips extends StatelessWidget {
  const _ChoiceChips({
    required this.label,
    required this.options,
    required this.value,
    required this.onPick,
    this.labels = const {},
  });
  final Map<String, String> labels;
  final String label;
  final List<String> options;
  final String? value;
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          children: [
            for (final o in options)
              ChoiceChip(
                key: ValueKey('chip-$o'),
                label: Text(labels[o] ?? o),
                selected: value == o,
                onSelected: (on) => onPick(on ? o : null),
              ),
          ],
        ),
      ],
    ),
  );
}

Future<List<AssistantChoice>> _safe(Future<List<AssistantChoice>> f) =>
    f.catchError((_) => <AssistantChoice>[]);

// ── Idea ────────────────────────────────────────────────────────────────────

class _IdeaFields extends StatelessWidget {
  const _IdeaFields({required this.d, required this.boot, required this.set});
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
        AssistantTextField(
          key: const ValueKey('f-title'),
          label: s.studioAssistantFieldTitle,
          value: _s(d['title']),
          onChanged: (v) => set('title', v),
        ),
        AssistantTextField(
          key: const ValueKey('f-title-ar'),
          label: s.studioAssistantFieldTitleAr,
          value: _s(d['title_ar']),
          onChanged: (v) => set('title_ar', v),
        ),
        AssistantTextField(
          key: const ValueKey('f-hook'),
          label: s.studioAssistantFieldHook,
          value: _s(d['hook']),
          maxLines: 3,
          onChanged: (v) => set('hook', v),
        ),
        AssistantTextField(
          key: const ValueKey('f-angle'),
          label: s.studioAssistantFieldAngle,
          value: _s(d['angle']),
          maxLines: 3,
          onChanged: (v) => set('angle', v),
        ),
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
      ],
    );
  }
}

// ── Tasks ───────────────────────────────────────────────────────────────────

class _TaskFields extends StatelessWidget {
  const _TaskFields({
    required this.posted,
    required this.d,
    required this.boot,
    required this.lookups,
    required this.onChanged,
  });
  final Map<String, dynamic> d;
  final StudioAssistantBootstrap boot;
  final AssistantLookups lookups;
  final DraftChanged onChanged;
  final List<({String endpoint, String id, String label})> posted;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final tasks = _list(d['tasks']);
    bool locked(int i) =>
        _postedHas(posted, 'task_create', _s(tasks[i]['text']));
    void commit(List<Map<String, dynamic>> next) =>
        onChanged({...d, 'tasks': next});
    void edit(int i, Map<String, dynamic> t) =>
        commit([for (var k = 0; k < tasks.length; k++) k == i ? t : tasks[k]]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < tasks.length; i++)
          _Locked(
            locked: locked(i),
            child: Container(
              key: ValueKey('task-$i'),
              margin: const EdgeInsets.only(bottom: StudioSpacing.sm),
              padding: const EdgeInsets.all(StudioSpacing.sm),
              decoration: BoxDecoration(
                border: Border.all(color: StudioColors.border),
                borderRadius: BorderRadius.circular(StudioRadii.sm),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: AssistantTextField(
                          key: ValueKey('task-$i-text'),
                          label: '${s.studioAssistantFieldTask} ${i + 1}',
                          value: _s(tasks[i]['text']),
                          maxLines: 3,
                          onChanged: (v) => edit(i, {...tasks[i], 'text': v}),
                        ),
                      ),
                      IconButton(
                        key: ValueKey('task-$i-remove'),
                        tooltip: s.studioAssistantRemove,
                        icon: const Icon(Icons.close),
                        onPressed: tasks.length <= 1
                            ? null
                            : () => commit([
                                for (var k = 0; k < tasks.length; k++)
                                  if (k != i) tasks[k],
                              ]),
                      ),
                    ],
                  ),
                  _PersonRow(
                    key: ValueKey('task-$i-assignee'),
                    label: s.studioAssistantFieldAssignee,
                    boot: boot,
                    value: _s(tasks[i]['assignee']),
                    onPick: (v) => edit(i, {...tasks[i], 'assignee': v}),
                  ),
                  _DateTimeRow(
                    keyPrefix: 'task-$i',
                    dateLabel: s.studioAssistantFieldDue,
                    timeLabel: s.studioAssistantFieldDueTime,
                    date: _s(tasks[i]['due']),
                    time: _s(tasks[i]['due_time']),
                    onDate: (v) => edit(i, {...tasks[i], 'due': v}),
                    onTime: (v) => edit(i, {...tasks[i], 'due_time': v}),
                  ),
                  AssistantPickRow(
                    key: ValueKey('task-$i-piece'),
                    label: s.studioAssistantFieldPiece,
                    value: _s(tasks[i]['piece_label']).isNotEmpty
                        ? _s(tasks[i]['piece_label'])
                        : _s(tasks[i]['piece_id']),
                    onClear: () => edit(i, {
                      ...tasks[i],
                      'piece_id': null,
                      'piece_label': null,
                    }),
                    onTap: () async {
                      final r = await showAssistantPicker(
                        context,
                        title: s.studioAssistantFieldPiece,
                        loader: (q) => lookups.pieces(q: q),
                      );
                      if (r != null) {
                        edit(i, {
                          ...tasks[i],
                          'piece_id': r.choice?.id,
                          'piece_label': r.choice?.name,
                        });
                      }
                    },
                  ),
                  AssistantPickRow(
                    key: ValueKey('task-$i-shoot'),
                    label: s.studioAssistantFieldShoot,
                    value: _s(tasks[i]['shoot_label']).isNotEmpty
                        ? _s(tasks[i]['shoot_label'])
                        : _s(tasks[i]['shoot_id']),
                    onClear: () => edit(i, {
                      ...tasks[i],
                      'shoot_id': null,
                      'shoot_label': null,
                    }),
                    onTap: () async {
                      final all = await _safe(lookups.shoots());
                      if (!context.mounted) return;
                      final r = await showAssistantPicker(
                        context,
                        title: s.studioAssistantFieldShoot,
                        searchable: false,
                        loader: localLoader(all),
                      );
                      if (r != null) {
                        edit(i, {
                          ...tasks[i],
                          'shoot_id': r.choice?.id,
                          'shoot_label': r.choice?.name,
                        });
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
        if (tasks.length < 10)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('task-add'),
              icon: const Icon(Icons.add, size: 18),
              label: Text(s.studioAssistantAddTask),
              onPressed: () => commit([
                ...tasks,
                {'text': ''},
              ]),
            ),
          ),
      ],
    );
  }
}

class _TaskDoneFields extends StatelessWidget {
  const _TaskDoneFields({
    required this.d,
    required this.lookups,
    required this.onChanged,
  });
  final Map<String, dynamic> d;
  final AssistantLookups lookups;
  final DraftChanged onChanged;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    return Column(
      children: [
        AssistantPickRow(
          key: const ValueKey('f-task'),
          label: s.studioAssistantFieldTask,
          value: _s(d['task_text']).isNotEmpty
              ? _s(d['task_text'])
              : _s(d['task_id']),
          onTap: () async {
            final r = await showAssistantPicker(
              context,
              title: s.studioAssistantFieldTask,
              allowNone: false,
              searchable: false,
              loader: (_) => lookups.openTasks(),
            );
            final c = r?.choice;
            if (c != null) {
              onChanged({...d, 'task_id': c.id, 'task_text': c.name});
            }
          },
        ),
        SwitchListTile(
          key: const ValueKey('f-skipped'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(s.studioAssistantFieldSkipped),
          value: d['skipped'] == true,
          onChanged: (v) => onChanged({...d, 'skipped': v}),
        ),
      ],
    );
  }
}

// ── Shoot ───────────────────────────────────────────────────────────────────

class _ShootFields extends StatelessWidget {
  const _ShootFields({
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

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final shots = _list(d['shots']);
    final shootPosted = posted.any((p) => p.endpoint.contains('shoots.create'));
    bool shotLocked(int i) =>
        _postedHas(posted, 'shot_set', _s(shots[i]['what']));
    void commit(List<Map<String, dynamic>> next) =>
        onChanged({...d, 'shots': next});
    void edit(int i, Map<String, dynamic> x) =>
        commit([for (var k = 0; k < shots.length; k++) k == i ? x : shots[k]]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Locked(
          locked: shootPosted,
          child: Column(
            children: [
              AssistantTextField(
                key: const ValueKey('f-title'),
                label: s.studioAssistantFieldTitle,
                value: _s(d['title']),
                onChanged: (v) => set('title', v),
              ),
              _DateTimeRow(
                dateLabel: s.studioAssistantFieldDate,
                timeLabel: s.studioAssistantFieldDueTime,
                date: _s(d['shoot_date']),
                time: _s(d['shoot_time']),
                onDate: (v) => set('shoot_date', v),
                onTime: (v) => set('shoot_time', v),
              ),
              AssistantTextField(
                key: const ValueKey('f-place'),
                label: s.studioAssistantFieldPlace,
                value: _s(d['place']),
                onChanged: (v) => set('place', v),
              ),
              _PersonRow(
                key: const ValueKey('f-lead'),
                label: s.studioAssistantFieldLead,
                boot: boot,
                value: _s(d['assignee']),
                onPick: (v) => set('assignee', v),
              ),
              AssistantTextField(
                key: const ValueKey('f-people'),
                label: s.studioAssistantFieldPeople,
                value: _s(d['people']),
                onChanged: (v) => set('people', v),
              ),
              AssistantTextField(
                key: const ValueKey('f-kit'),
                label: s.studioAssistantFieldKit,
                value: _s(d['kit']),
                maxLines: 2,
                onChanged: (v) => set('kit', v),
              ),
              AssistantTextField(
                key: const ValueKey('f-notes'),
                label: s.studioAssistantFieldNotes,
                value: _s(d['notes']),
                maxLines: 3,
                onChanged: (v) => set('notes', v),
              ),
            ],
          ),
        ),
        Text(
          '${s.studioAssistantFieldShots} (${shots.length})',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < shots.length; i++)
          _Locked(
            locked: shotLocked(i),
            child: Container(
              key: ValueKey('shot-$i'),
              margin: const EdgeInsets.only(bottom: StudioSpacing.sm),
              padding: const EdgeInsets.all(StudioSpacing.sm),
              decoration: BoxDecoration(
                border: Border.all(color: StudioColors.border),
                borderRadius: BorderRadius.circular(StudioRadii.sm),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        AssistantTextField(
                          key: ValueKey('shot-$i-what'),
                          label: '${s.studioAssistantFieldShotWhat} ${i + 1}',
                          value: _s(shots[i]['what']),
                          maxLines: 2,
                          onChanged: (v) => edit(i, {...shots[i], 'what': v}),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: AssistantTextField(
                                key: ValueKey('shot-$i-setup'),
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
                                key: ValueKey('shot-$i-len'),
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
                    key: ValueKey('shot-$i-remove'),
                    tooltip: s.studioAssistantRemove,
                    icon: const Icon(Icons.close),
                    onPressed: () => commit([
                      for (var k = 0; k < shots.length; k++)
                        if (k != i) shots[k],
                    ]),
                  ),
                ],
              ),
            ),
          ),
        if (shots.length < 30)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('shot-add'),
              icon: const Icon(Icons.add, size: 18),
              label: Text(s.studioAssistantAddShot),
              onPressed: () => commit([
                ...shots,
                {'what': ''},
              ]),
            ),
          ),
      ],
    );
  }
}

// ── Shot note ───────────────────────────────────────────────────────────────

class _ShotNoteFields extends StatelessWidget {
  const _ShotNoteFields({
    required this.d,
    required this.lookups,
    required this.onChanged,
  });
  final Map<String, dynamic> d;
  final AssistantLookups lookups;
  final DraftChanged onChanged;

  Future<void> _pick(BuildContext context, StudioAssistantStrings s) async {
    final shoots = await _safe(lookups.shoots());
    if (!context.mounted) return;
    final r = await showAssistantPicker(
      context,
      title: s.studioAssistantFieldShoot,
      allowNone: false,
      searchable: false,
      loader: localLoader(shoots),
    );
    final shoot = r?.choice;
    if (shoot == null || !context.mounted) return;
    final shots = await _safe(lookups.shots(shoot.id));
    if (!context.mounted) return;
    final p = await showAssistantPicker(
      context,
      title: s.studioAssistantFieldShot,
      allowNone: false,
      searchable: false,
      loader: localLoader(shots),
    );
    final c = p?.choice;
    if (c != null) {
      onChanged({
        ...d,
        'shot_id': c.id,
        'shot_label': c.name,
        'shoot_title': shoot.name,
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final label = [
      if (_s(d['shoot_title']).isNotEmpty) _s(d['shoot_title']),
      if (_s(d['shot_label']).isNotEmpty) _s(d['shot_label']),
    ].join(' / ');
    return Column(
      children: [
        AssistantPickRow(
          key: const ValueKey('f-shot'),
          label: s.studioAssistantFieldShot,
          value: label.isEmpty ? _s(d['shot_id']) : label,
          onTap: () => _pick(context, s),
        ),
        AssistantTextField(
          key: const ValueKey('f-note'),
          label: s.studioAssistantFieldNote,
          value: _s(d['note']),
          maxLines: 4,
          onChanged: (v) => onChanged({...d, 'note': v}),
        ),
      ],
    );
  }
}

// ── Comment on a cut ────────────────────────────────────────────────────────

class _CommentFields extends StatelessWidget {
  const _CommentFields({
    required this.d,
    required this.lookups,
    required this.onChanged,
  });
  final Map<String, dynamic> d;
  final AssistantLookups lookups;
  final DraftChanged onChanged;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    return Column(
      children: [
        AssistantPickRow(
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
                // The cut is the piece's current version; the server re-reads
                // it when you confirm.
                'version_id': c.extra,
              });
            }
          },
        ),
        AssistantTextField(
          key: const ValueKey('f-comment'),
          label: s.studioAssistantFieldComment,
          value: _s(d['body']),
          maxLines: 4,
          onChanged: (v) => onChanged({...d, 'body': v}),
        ),
        AssistantTextField(
          key: const ValueKey('f-frame'),
          label: s.studioAssistantFieldFrame,
          value: d['frame'] == null ? '' : _s(d['frame']),
          keyboardType: TextInputType.number,
          onChanged: (v) => onChanged({...d, 'frame': int.tryParse(v.trim())}),
        ),
      ],
    );
  }
}

// ── Reference ───────────────────────────────────────────────────────────────

class _ReferenceFields extends StatelessWidget {
  const _ReferenceFields({
    required this.d,
    required this.set,
    required this.hasPhoto,
  });
  final Map<String, dynamic> d;
  final void Function(String, Object?) set;
  final bool hasPhoto;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    return Column(
      children: [
        if (d['has_screenshot'] == true)
          Padding(
            padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
            child: Row(
              key: const ValueKey('f-screenshot'),
              children: [
                Icon(
                  hasPhoto
                      ? Icons.image_outlined
                      : Icons.image_not_supported_outlined,
                  size: 18,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    hasPhoto
                        ? s.studioAssistantScreenshotKept
                        : s.studioAssistantScreenshotMissing,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        AssistantTextField(
          key: const ValueKey('f-title'),
          label: s.studioAssistantFieldTitle,
          value: _s(d['title']),
          onChanged: (v) => set('title', v),
        ),
        AssistantTextField(
          key: const ValueKey('f-url'),
          label: s.studioAssistantFieldUrl,
          value: _s(d['url']),
          keyboardType: TextInputType.url,
          onChanged: (v) => set('url', v.trim().isEmpty ? null : v.trim()),
        ),
        AssistantTextField(
          key: const ValueKey('f-brand'),
          label: s.studioAssistantFieldBrand,
          value: _s(d['brand']),
          onChanged: (v) => set('brand', v),
        ),
        AssistantTextField(
          key: const ValueKey('f-text'),
          label: s.studioAssistantFieldText,
          value: _s(d['text']),
          maxLines: 3,
          onChanged: (v) => set('text', v),
        ),
        AssistantTextField(
          key: const ValueKey('f-why'),
          label: s.studioAssistantFieldWhy,
          value: _s(d['why']),
          maxLines: 2,
          onChanged: (v) => set('why', v),
        ),
        AssistantTextField(
          key: const ValueKey('f-take'),
          label: s.studioAssistantFieldTake,
          value: _s(d['take']),
          maxLines: 2,
          onChanged: (v) => set('take', v),
        ),
        _ChoiceChips(
          label: s.studioAssistantFieldMediaType,
          options: _mediaTypes,
          value: _s(d['media_type']).isEmpty ? null : _s(d['media_type']),
          onPick: (v) => set('media_type', v),
        ),
      ],
    );
  }
}

/// A step that is already saved: shown dimmed and not editable.
class _Locked extends StatelessWidget {
  const _Locked({required this.locked, required this.child});
  final bool locked;
  final Widget child;

  @override
  Widget build(BuildContext context) => locked
      ? AbsorbPointer(child: Opacity(opacity: 0.55, child: child))
      : child;
}
