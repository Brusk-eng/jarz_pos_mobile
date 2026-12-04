import 'dart:convert';

import 'package:flutter/foundation.dart';

/// The kinds the phase 1 server knows (`services/studio_assistant/schema.py`).
class StudioAssistantKind {
  StudioAssistantKind._();

  static const idea = 'idea';
  static const task = 'task';
  static const taskDone = 'task_done';
  static const shoot = 'shoot';
  static const shotNote = 'shot_note';
  static const comment = 'comment';
  static const reference = 'reference';
  static const ask = 'ask';
  static const briefing = 'briefing';
  static const unsupported = 'unsupported';
  static const study = 'study';

  // Phase 2.
  static const pieceNew = 'piece_new';
  static const pieceEdit = 'piece_edit';
  static const pieceMove = 'piece_move';
  static const postPlan = 'post_plan';
  static const postMove = 'post_move';
  static const postWont = 'post_wont';
  static const postPosted = 'post_posted';
  static const resultsRead = 'results_read';
  static const shootEdit = 'shoot_edit';
  // Phase 3 (Founder only, second confirm).
  static const approve = 'approve';
  static const sendBack = 'send_back';
  static const decide = 'decide';
  static const ideaKeep = 'idea_keep';
  static const ideaDrop = 'idea_drop';
  static const paid = 'paid';
  // Phase 4.
  static const caption = 'caption';
  static const script = 'script';
  static const shotListFromRef = 'shot_list_from_ref';

  /// The mode sheet's groups, in order (Ask also holds Briefing / Week).
  static const groupCapture = [
    idea,
    task,
    taskDone,
    shoot,
    shotNote,
    comment,
    reference,
  ];
  static const groupPlan = [
    pieceNew,
    pieceEdit,
    pieceMove,
    postPlan,
    postMove,
    postWont,
    postPosted,
    resultsRead,
    shootEdit,
  ];
  static const groupDecide = [
    approve,
    sendBack,
    decide,
    ideaKeep,
    ideaDrop,
    paid,
  ];
  static const groupCreate = [caption, script, shotListFromRef];
  static const groupAsk = [ask, study];

  /// Kinds that make a draft card.
  static const actions = [
    ...groupCapture,
    ...groupPlan,
    ...groupDecide,
    ...groupCreate,
  ];

  /// Every kind the mode sheet can list, in sheet order.
  static const sheetOrder = [
    ...groupCapture,
    ...groupPlan,
    ...groupDecide,
    ...groupCreate,
    ...groupAsk,
  ];

  static bool isAction(String? k) => actions.contains(k);
}

/// Request statuses the server uses.
class StudioAssistantStatus {
  StudioAssistantStatus._();

  static const draft = 'Draft';
  static const confirmed = 'Confirmed';
  static const discarded = 'Discarded';
  static const failed = 'Failed';
  static const answered = 'Answered';
  static const posting = 'Posting';
}

String? _str(Object? v) {
  if (v == null) return null;
  final s = v.toString();
  return s.isEmpty ? null : s;
}

List<Map<String, dynamic>> _maps(Object? v) => v is List
    ? [
        for (final e in v)
          if (e is Map) Map<String, dynamic>.from(e),
      ]
    : const [];

/// A person or a flavour the pickers offer (`key`/`id` + name).
@immutable
class AssistantChoice {
  const AssistantChoice(
    this.id,
    this.name, [
    this.sub,
    this.extra,
    this.modified,
  ]);
  final String id;
  final String name;

  /// A second line in a picker (a date, a stage).
  final String? sub;

  /// A hidden value carried with the choice (a piece's current version id).
  final String? extra;

  /// The record's `modified` as the server wrote it (a piece), so a card that
  /// swaps the piece also swaps its `base_modified`.
  final String? modified;

  @override
  bool operator ==(Object other) =>
      other is AssistantChoice && other.id == id && other.name == name;
  @override
  int get hashCode => Object.hash(id, name);
}

/// A nudge the server left for this person (`bootstrap.nudges[]`).
@immutable
class AssistantNudge {
  const AssistantNudge({
    required this.id,
    this.nudge,
    this.record,
    this.title = '',
    this.body = '',
    this.read = false,
    this.route,
    this.prefillText,
    this.prefillKind,
  });

  factory AssistantNudge.fromJson(Map<String, dynamic> j) {
    final p = j['prefill'] is Map
        ? Map<String, dynamic>.from(j['prefill'] as Map)
        : const <String, dynamic>{};
    return AssistantNudge(
      id: _str(j['id']) ?? '',
      nudge: _str(j['nudge']),
      record: _str(j['record']),
      title: _str(j['title']) ?? '',
      body: _str(j['body']) ?? '',
      read: j['read'] == true,
      route: _str(j['route']),
      prefillText: _str(p['text']),
      prefillKind: _str(p['kind']),
    );
  }

  final String id;
  final String? nudge;
  final String? record;
  final String title;
  final String body;
  final bool read;
  final String? route;
  final String? prefillText;

  /// A hint only (caption / ask / approve): never forced as the mode.
  final String? prefillKind;
}

/// `assistant.bootstrap`. Every key may be missing (an old or half-set-up
/// server): kinds off, no people, 120 s, 4 photos.
@immutable
class StudioAssistantBootstrap {
  const StudioAssistantBootstrap({
    this.kinds = const {},
    this.shadow = false,
    this.today,
    this.meKey,
    this.meName,
    this.people = const [],
    this.flavours = const [],
    this.maxAudioSeconds = 120,
    this.maxPhotos = 4,
    this.configured = true,
    this.lang,
    this.briefReady = false,
    this.briefWeekReady = false,
    this.secondConfirmKinds = const [],
    this.nudges = const [],
  });

  factory StudioAssistantBootstrap.fromJson(Map<String, dynamic> j) {
    final kinds = <String, bool>{};
    final rawKinds = j['kinds'];
    if (rawKinds is Map) {
      rawKinds.forEach((k, v) => kinds[k.toString()] = v == true);
    }
    final me = j['me'] is Map
        ? Map<String, dynamic>.from(j['me'] as Map)
        : null;
    return StudioAssistantBootstrap(
      kinds: kinds,
      shadow: j['shadow'] == true,
      today: _str(j['today']),
      meKey: _str(me?['key']),
      meName: _str(me?['name']),
      people: [
        for (final p in _maps(j['people']))
          if (_str(p['key']) != null)
            AssistantChoice(
              _str(p['key'])!,
              _str(p['name']) ?? _str(p['key'])!,
            ),
      ],
      flavours: [
        for (final p in _maps(j['flavours']))
          if (_str(p['id']) != null)
            AssistantChoice(_str(p['id'])!, _str(p['name']) ?? _str(p['id'])!),
      ],
      maxAudioSeconds: (j['max_audio_seconds'] as num?)?.toInt() ?? 120,
      maxPhotos: (j['max_photos'] as num?)?.toInt() ?? 4,
      configured: j['configured'] != false,
      lang: _str(j['lang']),
      briefReady: j['brief_ready'] == true,
      briefWeekReady: j['brief_week_ready'] == true,
      secondConfirmKinds: [
        if (j['second_confirm_kinds'] is List)
          for (final k in j['second_confirm_kinds'] as List) k.toString(),
      ],
      nudges: [for (final n in _maps(j['nudges'])) AssistantNudge.fromJson(n)],
    );
  }

  final Map<String, bool> kinds;
  final bool shadow;
  final String? today;
  final String? meKey;
  final String? meName;
  final List<AssistantChoice> people;
  final List<AssistantChoice> flavours;
  final int maxAudioSeconds;
  final int maxPhotos;
  final bool configured;
  final String? lang;
  final bool briefReady;
  final bool briefWeekReady;
  final List<String> secondConfirmKinds;
  final List<AssistantNudge> nudges;

  bool needsSecondConfirm(String kind) => secondConfirmKinds.contains(kind);

  bool allows(String kind) => kinds[kind] == true;

  /// Kinds the mode sheet offers (Auto and Briefing are always shown): the
  /// ones the server says are on, in the sheet's order. A kind this app does
  /// not know is left out (it has no card).
  List<String> get allowedKinds => [
    for (final k in StudioAssistantKind.sheetOrder)
      if (allows(k)) k,
  ];

  bool get briefingAllowed =>
      allows(StudioAssistantKind.briefing) || briefReady;
}

/// One briefing section: a title and label/value rows.
@immutable
class AssistantBriefSection {
  const AssistantBriefSection(this.title, this.rows);
  final String title;
  final List<({String label, String value})> rows;
}

/// An action or a stored request (`interpret`, `get_request`, a thread turn,
/// `confirm`, `discard`, `briefing`). Every key is optional.
@immutable
class StudioAssistantResult {
  const StudioAssistantResult({
    required this.request,
    this.kind,
    this.status,
    this.transcript,
    this.answer,
    this.warnings = const [],
    this.draft,
    this.rows = const [],
    this.say,
    this.askBack,
    this.tools = const [],
    this.batch,
    this.more = const [],
    this.thread,
    this.createdAt,
    this.inputText,
    this.hasImage = false,
    this.imageCount = 0,
    this.resultDoctype,
    this.resultName,
    this.error,
    this.errorCode,
    this.errorField,
    this.sections = const [],
    this.posted = const [],
    this.lang,
    this.briefingKind,
  });

  factory StudioAssistantResult.fromJson(Map<String, dynamic> j) {
    final draft = j['draft'];
    final rows = <({String label, String value})>[];
    final rawRows = j['rows'];
    if (rawRows is List) {
      for (final r in rawRows) {
        if (r is Map) {
          rows.add((
            label: r['label']?.toString() ?? '',
            value: r['value']?.toString() ?? '',
          ));
        }
      }
    }
    final sections = <AssistantBriefSection>[];
    final rawSections = j['sections'];
    if (rawSections is List) {
      for (final s in rawSections) {
        if (s is Map) {
          sections.add(
            AssistantBriefSection(s['title']?.toString() ?? '', [
              for (final r
                  in (s['rows'] is List ? s['rows'] as List : const []))
                if (r is Map)
                  (
                    label: r['label']?.toString() ?? '',
                    value: r['value']?.toString() ?? '',
                  ),
            ]),
          );
        }
      }
    }
    final count = (j['image_count'] as num?)?.toInt() ?? 0;
    return StudioAssistantResult(
      request: _str(j['request']) ?? '',
      kind: _str(j['kind']),
      status: _str(j['status']),
      transcript: _str(j['transcript']),
      answer: _str(j['answer']),
      warnings: [
        if (j['warnings'] is List)
          for (final w in j['warnings'] as List)
            if (w != null && w.toString().isNotEmpty) w.toString(),
      ],
      draft: draft is Map ? Map<String, dynamic>.from(draft) : null,
      rows: rows,
      say: _str(j['say']),
      askBack: _str(j['ask_back']),
      tools: [
        if (j['tools'] is List)
          for (final t in j['tools'] as List) t.toString(),
      ],
      batch: _str(j['batch']),
      more: [
        for (final m in _maps(j['more'])) StudioAssistantResult.fromJson(m),
      ],
      thread: _str(j['thread']),
      createdAt: _str(j['created_at']),
      inputText: _str(j['input_text']),
      hasImage: j['has_image'] == true || count > 0,
      imageCount: count,
      resultDoctype: _str(j['result_doctype']),
      resultName: _str(j['result_name']),
      error: _str(j['error']),
      errorCode: _str(j['error_code']),
      errorField: _str(j['error_field']),
      sections: sections,
      lang: _str(j['lang']),
      briefingKind: _str(j['briefing_kind']),
      posted: [
        for (final p in _maps(j['posted']))
          (
            endpoint: _str(p['endpoint']) ?? '',
            id: _str(p['id']) ?? '',
            label: _str(p['label']) ?? '',
          ),
      ],
    );
  }

  final String request;
  final String? kind;
  final String? status;
  final String? transcript;
  final String? answer;
  final List<String> warnings;
  final Map<String, dynamic>? draft;
  final List<({String label, String value})> rows;
  final String? say;
  final String? askBack;
  final List<String> tools;
  final String? batch;
  final List<StudioAssistantResult> more;
  final String? thread;
  final String? createdAt;
  final String? inputText;
  final bool hasImage;
  final int imageCount;
  final String? resultDoctype;
  final String? resultName;
  final String? error;
  final String? errorCode;
  final String? errorField;
  final List<AssistantBriefSection> sections;

  /// Steps of a partly failed confirm that are already saved: shown
  /// read-only; they cannot be edited or removed, and Discard is refused.
  final List<({String endpoint, String id, String label})> posted;

  /// "en" / "ar": the language of the words; picks the voice.
  final String? lang;
  final String? briefingKind;

  bool get isAction => StudioAssistantKind.isAction(kind);
  bool get isConfirmed => status == StudioAssistantStatus.confirmed;
  bool get isDiscarded => status == StudioAssistantStatus.discarded;
  bool get isFailed => status == StudioAssistantStatus.failed;

  /// A question or briefing answer, or the "not supported" line.
  bool get isAnswer =>
      !isAction &&
      (kind == StudioAssistantKind.ask ||
          kind == StudioAssistantKind.briefing ||
          kind == StudioAssistantKind.study ||
          kind == StudioAssistantKind.unsupported ||
          status == StudioAssistantStatus.answered);

  /// The first action and then the rest, flat.
  List<StudioAssistantResult> get flattened => [this, ...more];
}

/// One conversation in the history list.
@immutable
class AssistantThreadSummary {
  const AssistantThreadSummary({
    required this.thread,
    this.title,
    this.lastAt,
    this.count = 0,
    this.lastKind,
    this.lastStatus,
    this.preview,
  });

  factory AssistantThreadSummary.fromJson(Map<String, dynamic> j) =>
      AssistantThreadSummary(
        thread: _str(j['thread']) ?? '',
        title: _str(j['title']),
        lastAt: _str(j['last_at']),
        count: (j['count'] as num?)?.toInt() ?? 0,
        lastKind: _str(j['last_kind']),
        lastStatus: _str(j['last_status']),
        preview: _str(j['preview']),
      );

  final String thread;
  final String? title;
  final String? lastAt;
  final int count;
  final String? lastKind;
  final String? lastStatus;
  final String? preview;
}

@immutable
class AssistantThreadPage {
  const AssistantThreadPage({this.threads = const [], this.hasMore = false});

  factory AssistantThreadPage.fromJson(Map<String, dynamic> j) =>
      AssistantThreadPage(
        threads: [
          for (final t in _maps(j['threads']))
            AssistantThreadSummary.fromJson(t),
        ],
        hasMore: j['has_more'] == true,
      );

  final List<AssistantThreadSummary> threads;
  final bool hasMore;
}

@immutable
class AssistantThreadDetail {
  const AssistantThreadDetail({required this.thread, this.turns = const []});

  factory AssistantThreadDetail.fromJson(Map<String, dynamic> j) =>
      AssistantThreadDetail(
        thread: _str(j['thread']) ?? '',
        turns: [
          for (final t in _maps(j['turns'])) StudioAssistantResult.fromJson(t),
        ],
      );

  final String thread;
  final List<StudioAssistantResult> turns;
}

/// One photo in the composer's tray.
@immutable
class AssistantPhoto {
  const AssistantPhoto({required this.bytes, this.mime = 'image/jpeg'});
  final Uint8List bytes;
  final String mime;
}

/// The photos of one `interpret` call, as the server reads them.
List<Map<String, String>> encodePhotos(List<AssistantPhoto> photos) => [
  for (final p in photos) {'data': base64Encode(p.bytes), 'mime': p.mime},
];
