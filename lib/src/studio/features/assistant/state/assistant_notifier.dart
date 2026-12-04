import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../data/assistant_audio.dart';
import '../data/assistant_models.dart';
import '../../../core/l10n/studio_locale.dart';
import '../../session/state/studio_session_notifier.dart';
import '../data/assistant_repository.dart';
import '../data/assistant_speech.dart';

/// Failures the app finds itself, before anything reaches the server.
enum AssistantLocalError {
  micPermissionDenied,
  recordingFailed,
  recordingTooShort,
  recordingEmpty,
  audioTooLarge,
  imageTooLarge,
  nothingToSend,
  uploadFailed,
  uploadTimeout,
}

const int kStudioAssistantMaxAudioBytes = 14 * 1024 * 1024;

/// The server refuses a photo over 5 MB; the picker compresses (2000 px, 80%).
const int kStudioAssistantMaxImageBytes = 5 * 1024 * 1024;

enum AssistantPhase { idle, recording, sending }

enum AssistantCardStatus {
  /// An editable draft waiting for Confirm / Discard.
  draft,

  /// Uploading the screenshot, or `confirm` is running.
  confirming,

  /// Posted: [AssistantCard.result] names the record.
  confirmed,

  /// `discard` is running for this card.
  discarding,

  /// Thrown away; hidden.
  discarded,

  /// A stored request the server is posting right now (read-only).
  posting,

  /// A text answer (ask, briefing, unsupported).
  answered,
}

/// One action of a message: the server result, the draft as the person has
/// edited it, and what happened when they confirmed.
@immutable
class AssistantCard {
  const AssistantCard({
    required this.result,
    required this.status,
    this.draft,
    this.error,
    this.photos = const [],
  });

  factory AssistantCard.fromResult(
    StudioAssistantResult r, {
    List<AssistantPhoto> photos = const [],
  }) {
    final AssistantCardStatus status;
    if (r.status == StudioAssistantStatus.posting) {
      status = AssistantCardStatus.posting;
    } else if (r.isConfirmed) {
      status = AssistantCardStatus.confirmed;
    } else if (r.isDiscarded) {
      status = AssistantCardStatus.discarded;
    } else if (r.isAction) {
      status = AssistantCardStatus.draft;
    } else {
      status = AssistantCardStatus.answered;
    }
    return AssistantCard(
      result: r,
      status: status,
      draft: r.isAction ? r.draft : null,
      // A stored Failed request keeps its reason and its draft.
      error: r.isFailed ? (r.error ?? '') : null,
      photos: photos,
    );
  }

  final StudioAssistantResult result;
  final AssistantCardStatus status;

  /// The draft as the person has edited it.
  final Map<String, dynamic>? draft;

  /// Why the last confirm failed: the server's text (String) or an error
  /// object. While set the card stays editable with "Try again".
  final Object? error;

  /// The photos of the message this card came from (the reference
  /// screenshot is uploaded from here).
  final List<AssistantPhoto> photos;

  String get request => result.request;
  String get kind => result.kind ?? '';
  bool get isPending =>
      status == AssistantCardStatus.draft ||
      status == AssistantCardStatus.confirming ||
      status == AssistantCardStatus.discarding;

  /// A confirm or a discard is running for this card.
  bool get isBusy =>
      status == AssistantCardStatus.confirming ||
      status == AssistantCardStatus.discarding;

  AssistantCard copyWith({
    StudioAssistantResult? result,
    AssistantCardStatus? status,
    Map<String, dynamic>? draft,
    Object? error,
    bool clearError = false,
  }) => AssistantCard(
    result: result ?? this.result,
    status: status ?? this.status,
    draft: draft ?? this.draft,
    error: clearError ? null : (error ?? this.error),
    photos: photos,
  );
}

/// One message of the conversation (what the person sent) and the cards the
/// server made from it.
@immutable
class AssistantTurn {
  const AssistantTurn({
    this.userText,
    this.transcript,
    this.thumbs = const [],
    this.imageCount = 0,
    this.cards = const [],
    this.createdAt,
  });

  final String? userText;
  final String? transcript;
  final List<Uint8List> thumbs;
  final int imageCount;
  final List<AssistantCard> cards;
  final String? createdAt;

  bool get hasUserPart =>
      (userText ?? '').isNotEmpty ||
      (transcript ?? '').isNotEmpty ||
      thumbs.isNotEmpty ||
      imageCount > 0;

  AssistantTurn withCards(List<AssistantCard> next) => AssistantTurn(
    userText: userText,
    transcript: transcript,
    thumbs: thumbs,
    imageCount: imageCount,
    cards: next,
    createdAt: createdAt,
  );
}

@immutable
class StudioAssistantState {
  const StudioAssistantState({
    this.bootstrap,
    this.bootstrapLoading = true,
    this.bootstrapError,
    this.phase = AssistantPhase.idle,
    this.turns = const [],
    this.threadId,
    this.selectedKind,
    this.attachments = const [],
    this.recordingSeconds = 0,
    this.followUpOf,
    this.liveText,
    this.liveThumbs = const [],
    this.briefingLoading = false,
    this.threadLoading = false,
    this.error,
    this.errorSerial = 0,
    this.sentSerial = 0,
    this.speakerOn = false,
    this.prefillText,
    this.prefillSerial = 0,
  });

  final StudioAssistantBootstrap? bootstrap;
  final bool bootstrapLoading;
  final Object? bootstrapError;
  final AssistantPhase phase;
  final List<AssistantTurn> turns;
  final String? threadId;

  /// The mode pill: null = Auto.
  final String? selectedKind;
  final List<AssistantPhoto> attachments;
  final int recordingSeconds;

  /// The card request a voice reply answers (null for a new message).
  final String? followUpOf;

  /// What was just sent, shown while the server works.
  final String? liveText;
  final List<Uint8List> liveThumbs;
  final bool briefingLoading;
  final bool threadLoading;
  final Object? error;
  final int errorSerial;

  /// Bumps when a message was delivered (the screen clears its field).
  final int sentSerial;

  /// Read replies out loud (in the reply's language).
  final bool speakerOn;

  /// Text a nudge asks the screen to put in the field; [prefillSerial] bumps
  /// on every request so the screen reacts once.
  final String? prefillText;
  final int prefillSerial;

  bool get isEmpty => turns.isEmpty && phase != AssistantPhase.sending;
  bool get isBusy =>
      phase == AssistantPhase.sending || briefingLoading || threadLoading;
  bool get acceptsInput =>
      bootstrap != null && !isBusy && phase != AssistantPhase.recording;
  int get maxAudioSeconds => bootstrap?.maxAudioSeconds ?? 120;
  int get maxPhotos => bootstrap?.maxPhotos ?? 4;

  /// Any card that still waits for Confirm / Discard.
  bool get hasOpenDraft => turns.any((t) => t.cards.any((c) => c.isPending));

  StudioAssistantState copyWith({
    StudioAssistantBootstrap? bootstrap,
    bool? bootstrapLoading,
    Object? bootstrapError,
    bool clearBootstrapError = false,
    AssistantPhase? phase,
    List<AssistantTurn>? turns,
    String? threadId,
    bool clearThread = false,
    String? selectedKind,
    bool clearKind = false,
    List<AssistantPhoto>? attachments,
    int? recordingSeconds,
    String? followUpOf,
    bool clearFollowUp = false,
    String? liveText,
    List<Uint8List>? liveThumbs,
    bool clearLive = false,
    bool? briefingLoading,
    bool? threadLoading,
    Object? error,
    bool clearError = false,
    int? sentSerial,
    bool? speakerOn,
    String? prefillText,
    int? prefillSerial,
  }) => StudioAssistantState(
    bootstrap: bootstrap ?? this.bootstrap,
    bootstrapLoading: bootstrapLoading ?? this.bootstrapLoading,
    bootstrapError: clearBootstrapError
        ? null
        : (bootstrapError ?? this.bootstrapError),
    phase: phase ?? this.phase,
    turns: turns ?? this.turns,
    threadId: clearThread ? null : (threadId ?? this.threadId),
    selectedKind: clearKind ? null : (selectedKind ?? this.selectedKind),
    attachments: attachments ?? this.attachments,
    recordingSeconds: recordingSeconds ?? this.recordingSeconds,
    followUpOf: clearFollowUp ? null : (followUpOf ?? this.followUpOf),
    liveText: clearLive ? null : (liveText ?? this.liveText),
    liveThumbs: clearLive ? const [] : (liveThumbs ?? this.liveThumbs),
    briefingLoading: briefingLoading ?? this.briefingLoading,
    threadLoading: threadLoading ?? this.threadLoading,
    error: clearError ? null : (error ?? this.error),
    errorSerial: error != null ? errorSerial + 1 : errorSerial,
    sentSerial: sentSerial ?? this.sentSerial,
    speakerOn: speakerOn ?? this.speakerOn,
    prefillText: prefillText ?? this.prefillText,
    prefillSerial: prefillSerial ?? this.prefillSerial,
  );
}

final studioAssistantProvider =
    NotifierProvider.autoDispose<StudioAssistantNotifier, StudioAssistantState>(
      StudioAssistantNotifier.new,
    );

class StudioAssistantNotifier
    extends AutoDisposeNotifier<StudioAssistantState> {
  AudioRecorder? _recorder;
  Timer? _ticker;
  bool _stopping = false;
  bool _alive = true;

  /// The screen's typed text, so a recording that stops at the time limit
  /// sends it too.
  String Function()? typedTextSource;

  /// The app's language, sent with every interpret / briefing / bootstrap.
  String get _lang =>
      ref.read(studioLocaleProvider).languageCode == 'en' ? 'en' : 'ar';

  StudioAssistantRepository get _repo =>
      ref.read(studioAssistantRepositoryProvider);
  AudioRecorder get _audio => _recorder ??= AudioRecorder();

  @override
  StudioAssistantState build() {
    // A different person (sign-out, user switch) starts from nothing: the
    // provider rebuilds, so state, thread and bootstrap are fresh. Leaving the
    // screen disposes it (autoDispose), which cancels a recording.
    ref.watch(studioSessionProvider.select((a) => a.valueOrNull?.user));
    // The server words everything in `lang`: reload when the app's language
    // changes.
    ref.listen(studioLocaleProvider, (prev, next) {
      if (prev != null && prev.languageCode != next.languageCode) {
        loadBootstrap();
      }
    });
    ref.onDispose(() {
      _alive = false;
      _ticker?.cancel();
      final r = _recorder;
      if (r != null) {
        () async {
          try {
            if (await r.isRecording()) await r.cancel();
            await r.dispose();
          } catch (_) {}
        }();
      }
    });
    Future<void>.microtask(loadBootstrap);
    return const StudioAssistantState();
  }

  /// A copy of a draft without `confirmed_twice` (never kept on the card).
  Map<String, dynamic> _clean(Map<String, dynamic>? d) =>
      Map<String, dynamic>.from(d ?? const {})..remove('confirmed_twice');

  void _set(StudioAssistantState s) {
    if (_alive) state = s;
  }

  void _fail(Object error) =>
      _set(state.copyWith(error: error, phase: AssistantPhase.idle));

  // ── Bootstrap ────────────────────────────────────────────────────────────

  Future<void> loadBootstrap() async {
    _set(state.copyWith(bootstrapLoading: true, clearBootstrapError: true));
    try {
      final boot = await _repo.bootstrap(lang: _lang);
      _set(state.copyWith(bootstrap: boot, bootstrapLoading: false));
    } catch (e) {
      _set(state.copyWith(bootstrapLoading: false, bootstrapError: e));
    }
  }

  // ── Mode and photos ──────────────────────────────────────────────────────

  void selectKind(String? kind) => _set(
    kind == null
        ? state.copyWith(clearKind: true)
        : state.copyWith(selectedKind: kind),
  );

  /// Adds photos to the tray (up to the server's limit). Returns false when
  /// some did not fit.
  bool addPhotos(List<AssistantPhoto> photos) {
    final room = state.maxPhotos - state.attachments.length;
    final fit = [
      for (final p in photos)
        if (p.bytes.isNotEmpty &&
            p.bytes.length <= kStudioAssistantMaxImageBytes)
          p,
    ].take(room < 0 ? 0 : room).toList();
    if (photos.any((p) => p.bytes.length > kStudioAssistantMaxImageBytes)) {
      _set(state.copyWith(error: AssistantLocalError.imageTooLarge));
    }
    if (fit.isNotEmpty) {
      _set(state.copyWith(attachments: [...state.attachments, ...fit]));
    }
    return fit.length == photos.length;
  }

  void removePhoto(int index) {
    if (index < 0 || index >= state.attachments.length) return;
    _set(
      state.copyWith(
        attachments: [
          for (var i = 0; i < state.attachments.length; i++)
            if (i != index) state.attachments[i],
        ],
      ),
    );
  }

  // ── Voice ────────────────────────────────────────────────────────────────

  Future<bool> _ensureMicPermission() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return (await Permission.microphone.request()).isGranted;
    }
    return _audio.hasPermission();
  }

  /// Starts recording a new message, or (with [followUpOf]) a spoken reply to
  /// that card's question.
  Future<void> startRecording({String? followUpOf}) async {
    if (state.phase == AssistantPhase.recording || state.isBusy) return;
    if (followUpOf == null && !state.acceptsInput) return;
    // Never talk over the person.
    _speechToken++;
    unawaited(ref.read(studioAssistantSpeechProvider).stop());
    try {
      if (!await _ensureMicPermission()) {
        _fail(AssistantLocalError.micPermissionDenied);
        return;
      }
      final path = await newAssistantRecordingPath();
      final config = kIsWeb
          ? const RecordConfig(
              encoder: AudioEncoder.wav,
              sampleRate: 16000,
              numChannels: 1,
            )
          : const RecordConfig(
              encoder: AudioEncoder.aacLc,
              bitRate: 64000,
              sampleRate: 44100,
              numChannels: 1,
            );
      await _audio.start(config, path: path);
      if (!_alive) return;
      _stopping = false;
      _set(
        state.copyWith(
          phase: AssistantPhase.recording,
          recordingSeconds: 0,
          clearError: true,
          followUpOf: followUpOf,
          clearFollowUp: followUpOf == null,
        ),
      );
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!_alive || state.phase != AssistantPhase.recording) return;
        final next = state.recordingSeconds + 1;
        _set(state.copyWith(recordingSeconds: next));
        if (next >= state.maxAudioSeconds) {
          final text = state.followUpOf == null
              ? typedTextSource?.call().trim()
              : null;
          stopRecordingAndSend(text: (text ?? '').isEmpty ? null : text);
        }
      });
    } catch (_) {
      _fail(AssistantLocalError.recordingFailed);
    }
  }

  void _endRecording() {
    _set(
      state.copyWith(
        phase: AssistantPhase.idle,
        recordingSeconds: 0,
        clearFollowUp: true,
      ),
    );
  }

  /// Stops the mic and sends the note with any [text] typed and the tray's
  /// photos, as one message.
  Future<void> stopRecordingAndSend({String? text}) async {
    if (state.phase != AssistantPhase.recording || _stopping) return;
    _stopping = true;
    _ticker?.cancel();
    final seconds = state.recordingSeconds;
    final followUp = state.followUpOf;
    String? location;
    try {
      location = await _audio.stop();
    } catch (_) {
      location = null;
    }
    if (!_alive) return;
    if (location == null || (location.isEmpty && !kIsWeb)) {
      _endRecording();
      _fail(AssistantLocalError.recordingFailed);
      return;
    }
    if (seconds < 1) {
      await discardAssistantRecording(location);
      _endRecording();
      _fail(AssistantLocalError.recordingTooShort);
      return;
    }
    Uint8List bytes;
    try {
      bytes = await readAssistantRecording(location);
    } catch (_) {
      bytes = Uint8List(0);
    }
    if (!_alive) return;
    if (bytes.isEmpty) {
      _endRecording();
      _fail(AssistantLocalError.recordingEmpty);
      return;
    }
    if (bytes.length > kStudioAssistantMaxAudioBytes) {
      _endRecording();
      _fail(AssistantLocalError.audioTooLarge);
      return;
    }
    await _interpret(
      text: text,
      audioData: base64Encode(bytes),
      audioMime: kIsWeb ? 'audio/wav' : 'audio/mp4',
      followUpOf: followUp,
    );
  }

  Future<void> cancelRecording() async {
    if (state.phase != AssistantPhase.recording) return;
    _ticker?.cancel();
    try {
      await _audio.cancel();
    } catch (_) {}
    _endRecording();
  }

  /// Runs the voice path without a microphone (tests only).
  @visibleForTesting
  Future<void> debugSendVoice({String? text, String? followUpOf}) => _interpret(
    text: text,
    audioData: 'AAAA',
    audioMime: 'audio/mp4',
    followUpOf: followUpOf,
  );

  @visibleForTesting
  void debugSetRecording(int seconds) => _set(
    state.copyWith(phase: AssistantPhase.recording, recordingSeconds: seconds),
  );

  // ── Sending ──────────────────────────────────────────────────────────────

  /// Sends the typed [text] and the tray's photos as one message.
  Future<void> sendText(String text) async {
    if (!state.acceptsInput) return;
    final t = text.trim();
    if (t.isEmpty && state.attachments.isEmpty) {
      _fail(AssistantLocalError.nothingToSend);
      return;
    }
    await _interpret(text: t);
  }

  /// A typed reply to the question on card [request] (or an edit by words).
  Future<void> sendFollowUp(String request, String text) async {
    if (state.isBusy || text.trim().isEmpty) return;
    await _interpret(text: text.trim(), followUpOf: request);
  }

  Future<void> _interpret({
    String? text,
    String? audioData,
    String? audioMime,
    String? followUpOf,
  }) async {
    final photos = followUpOf == null
        ? state.attachments
        : const <AssistantPhoto>[];
    _set(
      state.copyWith(
        phase: AssistantPhase.sending,
        clearError: true,
        clearFollowUp: true,
        recordingSeconds: 0,
        liveText: (text ?? '').isNotEmpty
            ? text
            : (audioData != null ? '' : null),
        liveThumbs: [for (final p in photos) p.bytes],
      ),
    );
    try {
      final r = await _repo.interpret(
        text: text,
        audioData: audioData,
        audioMime: audioMime,
        photos: photos,
        kind: followUpOf == null ? state.selectedKind : null,
        thread: state.threadId,
        followUpOf: followUpOf,
        lang: _lang,
      );
      if (!_alive) return;
      _speak(r.flattened);
      final results = r.flattened;
      if (followUpOf != null) {
        // The revised card takes the place of the one it answers.
        final turns = [
          for (final t in state.turns)
            t.withCards([
              for (final c in t.cards)
                if (c.request == followUpOf)
                  AssistantCard.fromResult(results.first, photos: c.photos)
                else
                  c,
            ]),
        ];
        _set(
          state.copyWith(
            phase: AssistantPhase.idle,
            turns: turns,
            threadId: r.thread,
            clearLive: true,
            sentSerial: state.sentSerial + 1,
          ),
        );
        return;
      }
      final turn = AssistantTurn(
        userText: (text ?? '').isEmpty ? null : text,
        transcript: r.transcript,
        thumbs: [for (final p in photos) p.bytes],
        imageCount: photos.length,
        cards: [
          for (final x in results) AssistantCard.fromResult(x, photos: photos),
        ],
      );
      _set(
        state.copyWith(
          phase: AssistantPhase.idle,
          turns: [...state.turns, turn],
          threadId: r.thread,
          attachments: const [],
          clearLive: true,
          sentSerial: state.sentSerial + 1,
        ),
      );
    } catch (e) {
      if (!_alive) return;
      // Nothing was delivered: the text and the photos stay where they are.
      // Nothing was delivered. Only the sending bits go back: the cards stay
      // as they are now (they may have changed meanwhile).
      _set(
        state.copyWith(phase: AssistantPhase.idle, clearLive: true, error: e),
      );
    }
  }

  // ── Cards ────────────────────────────────────────────────────────────────

  void _updateCard(
    String request,
    AssistantCard Function(AssistantCard c) change,
  ) {
    _set(
      state.copyWith(
        turns: [
          for (final t in state.turns)
            t.withCards([
              for (final c in t.cards) c.request == request ? change(c) : c,
            ]),
        ],
      ),
    );
  }

  AssistantCard? card(String request) {
    for (final t in state.turns) {
      for (final c in t.cards) {
        if (c.request == request) return c;
      }
    }
    return null;
  }

  /// Replaces the draft of card [request] with the person's edit.
  void editDraft(String request, Map<String, dynamic> draft) => _updateCard(
    request,
    (c) => c.status == AssistantCardStatus.draft ? c.copyWith(draft: draft) : c,
  );

  /// Confirm: a reference with a screenshot uploads it first (through the
  /// Studio media flow) and puts the media id into the draft, then posts.
  ///
  /// [twice] is the Founder's SECOND explicit tap (the app shows a dialog
  /// first): the draft goes out with `confirmed_twice: true`.
  Future<void> confirm(String request, {bool twice = false}) async {
    final c = card(request);
    if (c == null || c.status != AssistantCardStatus.draft) return;
    // The card's draft never holds `confirmed_twice`: only the copy that goes
    // to the server does.
    var draft = _clean(c.draft);
    Map<String, dynamic> wire() =>
        twice ? {...draft, 'confirmed_twice': true} : draft;
    _updateCard(
      request,
      (x) =>
          x.copyWith(status: AssistantCardStatus.confirming, clearError: true),
    );
    try {
      if (c.kind == StudioAssistantKind.reference &&
          draft['has_screenshot'] == true &&
          (draft['image_media_id'] ?? '').toString().isEmpty &&
          c.photos.isNotEmpty) {
        final photo = c.photos.first;
        try {
          final id = await ref
              .read(assistantImageUploaderProvider)
              .upload(photo.bytes, photo.mime);
          draft = {...draft, 'image_media_id': id};
          // Kept on the card: a retry after a failed confirm does not upload
          // the same picture twice.
          _updateCard(request, (x) => x.copyWith(draft: draft));
        } catch (e) {
          if (!_alive) return;
          _updateCard(
            request,
            (x) => x.copyWith(
              status: AssistantCardStatus.draft,
              error: e is TimeoutException
                  ? AssistantLocalError.uploadTimeout
                  : AssistantLocalError.uploadFailed,
            ),
          );
          return;
        }
      }
      final r = await _repo.confirm(request, wire());
      if (!_alive) return;
      if (r.isConfirmed) {
        _updateCard(
          request,
          (x) => x.copyWith(
            result: r,
            status: AssistantCardStatus.confirmed,
            draft: r.draft == null ? draft : _clean(r.draft),
            clearError: true,
          ),
        );
      } else {
        // Failed: the server kept the draft and says why; retry sends the
        // (possibly edited) draft for the same request.
        _updateCard(
          request,
          (x) => x.copyWith(
            result: r,
            status: AssistantCardStatus.draft,
            draft: r.draft == null ? draft : _clean(r.draft),
            // No text from the server: the screen shows a localized generic.
            error: r.error ?? '',
          ),
        );
      }
    } catch (e) {
      if (!_alive) return;
      _updateCard(
        request,
        (x) => x.copyWith(
          status: AssistantCardStatus.draft,
          draft: draft,
          error: e,
        ),
      );
    }
  }

  Future<void> discard(String request) async {
    final c = card(request);
    // One at a time per card: a second tap, or a Confirm while the discard
    // runs, finds the card no longer a plain draft.
    if (c == null || c.status != AssistantCardStatus.draft) return;
    if (c.result.posted.isNotEmpty) return; // the server refuses it anyway
    _updateCard(
      request,
      (x) =>
          x.copyWith(status: AssistantCardStatus.discarding, clearError: true),
    );
    try {
      await _repo.discard(request);
      if (!_alive) return;
      _updateCard(
        request,
        (x) =>
            x.copyWith(status: AssistantCardStatus.discarded, clearError: true),
      );
    } catch (e) {
      if (!_alive) return;
      // Back to a draft; the phase belongs to whatever else is running.
      _updateCard(
        request,
        (x) => x.copyWith(status: AssistantCardStatus.draft),
      );
      _set(state.copyWith(error: e));
    }
  }

  // ── Briefing ─────────────────────────────────────────────────────────────

  /// [week] asks for the Sunday review instead of today's briefing.
  Future<void> loadBriefing({bool week = false}) async {
    if (!state.acceptsInput) return;
    _set(state.copyWith(briefingLoading: true, clearError: true));
    try {
      final r = await _repo.briefing(kind: week ? 'week' : null, lang: _lang);
      if (!_alive) return;
      _speak(r.flattened);
      _set(
        state.copyWith(
          briefingLoading: false,
          turns: [
            ...state.turns,
            AssistantTurn(
              cards: [
                AssistantCard(result: r, status: AssistantCardStatus.answered),
              ],
            ),
          ],
        ),
      );
    } catch (e) {
      _set(state.copyWith(briefingLoading: false, error: e));
    }
  }

  // ── Speaker and nudges ───────────────────────────────────────────────────

  void setSpeaker(bool on) {
    if (!on) _speechToken++;
    _set(state.copyWith(speakerOn: on));
    if (!on) ref.read(studioAssistantSpeechProvider).stop();
  }

  int _speechToken = 0;

  /// Reads the replies in the voice of THEIR language, one after another.
  void _speak(List<StudioAssistantResult> results) {
    if (!state.speakerOn) return;
    final speech = ref.read(studioAssistantSpeechProvider);
    final token = ++_speechToken;
    () async {
      for (final r in results) {
        if (!_alive || token != _speechToken) return;
        final text = (r.say ?? r.answer ?? '').trim();
        if (text.isNotEmpty) await speech.speak(text, lang: r.lang);
      }
    }();
  }

  /// A nudge was tapped: its text goes into the field, ready to send.
  void prefill(String text) => _set(
    state.copyWith(prefillText: text, prefillSerial: state.prefillSerial + 1),
  );

  // ── Conversations ────────────────────────────────────────────────────────

  void newConversation() {
    if (state.isBusy || state.phase == AssistantPhase.recording) return;
    _set(
      StudioAssistantState(
        bootstrap: state.bootstrap,
        bootstrapLoading: false,
        speakerOn: state.speakerOn,
        selectedKind: state.selectedKind,
        sentSerial: state.sentSerial + 1,
        errorSerial: state.errorSerial,
      ),
    );
  }

  /// Opens a past conversation (read from the server), keeping the current
  /// one when the call fails.
  Future<void> openThread(String thread) async {
    if (state.isBusy || state.phase == AssistantPhase.recording) return;
    _set(state.copyWith(threadLoading: true, clearError: true));
    try {
      final d = await _repo.getThread(thread);
      if (!_alive) return;
      _set(
        state.copyWith(
          threadLoading: false,
          threadId: d.thread.isEmpty ? thread : d.thread,
          turns: _turnsOf(d.turns),
          attachments: const [],
        ),
      );
    } catch (e) {
      _set(state.copyWith(threadLoading: false, error: e));
    }
  }

  /// Stored requests grouped by `batch` into messages.
  List<AssistantTurn> _turnsOf(List<StudioAssistantResult> stored) {
    final turns = <AssistantTurn>[];
    final lastBatch = <String?>[];
    for (final r in stored) {
      final batch = r.batch ?? r.request;
      final i = lastBatch.indexOf(batch);
      final c = AssistantCard.fromResult(r);
      if (i >= 0) {
        turns[i] = turns[i].withCards([...turns[i].cards, c]);
      } else {
        lastBatch.add(batch);
        turns.add(
          AssistantTurn(
            userText: r.inputText,
            transcript: r.transcript,
            imageCount: r.imageCount,
            cards: [c],
            createdAt: r.createdAt,
          ),
        );
      }
    }
    return turns;
  }
}
