import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../data/assistant_audio_file.dart';
import '../data/assistant_models.dart';
import '../data/assistant_repository.dart';
import '../data/assistant_speech.dart';

/// Where the screen is in one request's life.
enum AssistantPhase {
  /// Waiting for input (mic / camera / gallery / text).
  idle,

  /// The mic is open; [AssistantState.recordingSeconds] counts up.
  recording,

  /// `interpret` is running.
  sending,

  /// An editable draft card is shown.
  draft,

  /// A text answer (stock question / unsupported) is shown.
  answer,

  /// `confirm` is running.
  confirming,

  /// Posted: [AssistantState.confirmResult] names the document.
  done,
}

/// Failures the app detects itself, before anything reaches the server. The
/// screen turns each into a localized sentence.
enum AssistantLocalError {
  micPermissionDenied,
  recordingFailed,
  recordingTooShort,
  recordingEmpty,
  audioTooLarge,
  imageEmpty,
  imageTooLarge,
  nothingToSend,
  draftIncomplete,

  /// A deep-linked request was discarded (or is not the user's any more).
  requestClosed,
}

/// One photo waiting in the composer's tray.
@immutable
class AssistantPhoto {
  const AssistantPhoto({required this.bytes, this.mime = 'image/jpeg'});

  final Uint8List bytes;
  final String mime;
}

/// Photos per message (addendum A).
const int kAssistantMaxPhotos = 4;

/// Decoded upload caps from the contract.
const int kAssistantMaxAudioBytes = 14 * 1024 * 1024;
const int kAssistantMaxImageBytes = 8 * 1024 * 1024;

/// Where one action card is in its life.
enum AssistantCardStatus {
  /// An editable draft waiting for Confirm / Discard.
  draft,

  /// `confirm` is running for this card.
  confirming,

  /// Posted: [AssistantCard.confirmResult] names the document.
  confirmed,

  /// Thrown away; hidden.
  discarded,

  /// A text answer (stock question, business question, unsupported).
  answered,
}

/// One action of the voice note: its server result, the draft as the user has
/// edited it, and what happened when it was confirmed. Cards are independent.
@immutable
class AssistantCard {
  const AssistantCard({
    required this.result,
    required this.status,
    this.draft,
    this.confirmResult,
    this.confirmError,
  });

  final AssistantInterpretResult result;
  final AssistantCardStatus status;

  /// The draft as the user has edited it (starts as [result]'s draft).
  final AssistantDraft? draft;
  final AssistantConfirmResult? confirmResult;

  /// Why the last confirm failed (G4). While set, the card stays editable,
  /// shows this reason and offers "Try again"; confirming again sends the
  /// edited draft for the same request.
  final Object? confirmError;

  bool get isPending =>
      status == AssistantCardStatus.draft ||
      status == AssistantCardStatus.confirming;

  AssistantCard copyWith({
    AssistantCardStatus? status,
    AssistantDraft? draft,
    AssistantConfirmResult? confirmResult,
    Object? confirmError,
    bool clearConfirmError = false,
  }) => AssistantCard(
    result: result,
    status: status ?? this.status,
    draft: draft ?? this.draft,
    confirmResult: confirmResult ?? this.confirmResult,
    confirmError: clearConfirmError
        ? null
        : (confirmError ?? this.confirmError),
  );
}

/// How a finished turn of the conversation ended.
enum AssistantTurnStatus {
  /// A text answer.
  answered,

  /// Posted.
  confirmed,

  /// Thrown away.
  discarded,

  /// Failed with nothing to edit (an error line).
  failed,

  /// A draft that was never confirmed or discarded (can be reopened).
  open,
}

/// One earlier exchange of the conversation: what the user said and what the
/// assistant did with it. Rendered read-only and compact.
@immutable
class AssistantTurn {
  const AssistantTurn({
    required this.result,
    required this.status,
    this.confirmResult,
    this.userText,
    this.transcript,
    this.voice = false,
    this.imageCount = 0,
    this.images = const [],
    this.showUser = true,
  });

  /// The request payload (kind, answer, draft, status...).
  final AssistantInterpretResult result;
  final AssistantTurnStatus status;
  final AssistantConfirmResult? confirmResult;

  /// What the user typed.
  final String? userText;

  /// What a voice note said (shown with a mic icon, after the typed text).
  final String? transcript;
  final bool voice;

  /// How many photos came with the message ("📷 ×N").
  final int imageCount;

  /// The photos sent in this session (not kept for turns from the history).
  final List<Uint8List> images;

  /// False for the 2nd..nth action of one note (the bubble is shown once).
  final bool showUser;

  /// A turn rebuilt from a request the server returned (history).
  factory AssistantTurn.fromResult(
    AssistantInterpretResult result, {
    bool showUser = true,
  }) {
    final typed = result.inputText;
    final spoken = result.transcript;
    final status = result.isDiscarded
        ? AssistantTurnStatus.discarded
        : result.isConfirmed
        ? AssistantTurnStatus.confirmed
        : (result.hasDraft
              ? AssistantTurnStatus.open
              : (result.isFailed
                    ? AssistantTurnStatus.failed
                    : AssistantTurnStatus.answered));
    return AssistantTurn(
      result: result,
      status: status,
      confirmResult: status == AssistantTurnStatus.confirmed
          ? AssistantConfirmResult(
              ok: true,
              request: result.request,
              kind: result.kind,
              resultDoctype: result.resultDoctype,
              resultName: result.resultName,
              message: result.answer,
              alreadyConfirmed: true,
            )
          : null,
      userText: (typed != null && typed.isNotEmpty) ? typed : null,
      transcript: spoken,
      voice: spoken != null,
      imageCount: result.imageCount,
      showUser: showUser,
    );
  }
}

@immutable
class AssistantState {
  const AssistantState({
    this.bootstrapLoading = true,
    this.bootstrap,
    this.bootstrapError,
    this.selectedKind,
    this.phase = AssistantPhase.idle,
    this.recordingSeconds = 0,
    this.cards = const [],
    this.error,
    this.errorSerial = 0,
    this.liveImages = const [],
    this.attachments = const [],
    this.lastInputWasVoice = false,
    this.speakerPref,
    this.followUpIndex,
    this.briefing,
    this.briefingLoading = false,
    this.threadId,
    this.pastTurns = const [],
    this.liveText,
    this.threadLoading = false,
    this.sentSerial = 0,
  });

  /// The conversation the next message continues; null = a new one (v8).
  final String? threadId;

  /// Earlier exchanges of this conversation, oldest first (v8).
  final List<AssistantTurn> pastTurns;

  /// What was typed for the live exchange (its user bubble).
  final String? liveText;

  /// A conversation is being opened from the history.
  final bool threadLoading;

  /// Bumped when a message was delivered: the screen then empties the field
  /// (a failed send leaves the typed text and photos where they were).
  final int sentSerial;

  /// Nothing on screen yet: no turns, no live exchange, no briefing.
  bool get isEmptyConversation =>
      pastTurns.isEmpty &&
      cards.isEmpty &&
      briefing == null &&
      (phase == AssistantPhase.idle || phase == AssistantPhase.recording) &&
      !threadLoading;

  /// The card a voice reply / voice edit is recording or sending for; null
  /// when the mic or the request belongs to a fresh note.
  final int? followUpIndex;

  /// The morning briefing, while it is shown above the cards.
  final AssistantBriefing? briefing;
  final bool briefingLoading;

  final bool bootstrapLoading;
  final AssistantBootstrap? bootstrap;
  final Object? bootstrapError;

  /// The kind chip; null = Auto (the model decides).
  final String? selectedKind;
  final AssistantPhase phase;
  final int recordingSeconds;

  /// The actions of the last note, in the order said (first = the v1 result).
  final List<AssistantCard> cards;

  /// The last failure: an [AssistantLocalError] or a network/server error.
  final Object? error;

  /// Bumped on every new [error], so the screen shows each one once.
  final int errorSerial;

  /// Thumbnails of the photos sent with the live exchange.
  final List<Uint8List> liveImages;

  /// The composer's photo tray (max [kAssistantMaxPhotos]).
  final List<AssistantPhoto> attachments;

  /// Whether the last request was a voice note (drives the speaker default).
  final bool lastInputWasVoice;

  /// The user's own speaker choice, remembered per device; null = never set.
  final bool? speakerPref;

  /// Spoken replies: the user's choice, else on after a voice note only.
  bool get speakerOn => speakerPref ?? lastInputWasVoice;

  // First-action views, kept for the single-card callers.
  AssistantCard? get firstCard => cards.isEmpty ? null : cards.first;
  AssistantInterpretResult? get result => firstCard?.result;
  AssistantDraft? get draft => firstCard?.draft;

  /// The first posted card's result.
  AssistantConfirmResult? get confirmResult {
    for (final card in cards) {
      if (card.confirmResult != null) return card.confirmResult;
    }
    return null;
  }

  /// The first failed confirm's reason.
  Object? get confirmError {
    for (final card in cards) {
      if (card.confirmError != null) return card.confirmError;
    }
    return null;
  }

  bool get confirmFailed => confirmError != null;

  /// Cards still on screen, with their position in the note.
  int get visibleCardCount =>
      cards.where((c) => c.status != AssistantCardStatus.discarded).length;

  int get maxAudioSeconds => bootstrap?.maxAudioSeconds ?? 120;

  bool get isBusy =>
      phase == AssistantPhase.sending || phase == AssistantPhase.confirming;

  /// Input (mic, camera, text) is accepted only when nothing is pending.
  bool get acceptsInput =>
      !threadLoading &&
      (phase == AssistantPhase.idle ||
          phase == AssistantPhase.answer ||
          phase == AssistantPhase.done);

  AssistantState copyWith({
    bool? bootstrapLoading,
    AssistantBootstrap? bootstrap,
    Object? bootstrapError,
    bool clearBootstrapError = false,
    String? selectedKind,
    bool clearSelectedKind = false,
    AssistantPhase? phase,
    int? recordingSeconds,
    List<AssistantCard>? cards,
    bool clearCards = false,
    Object? error,
    bool clearError = false,
    List<Uint8List>? liveImages,
    bool clearSentImage = false,
    List<AssistantPhoto>? attachments,
    bool? lastInputWasVoice,
    bool? speakerPref,
    int? followUpIndex,
    bool clearFollowUp = false,
    AssistantBriefing? briefing,
    bool clearBriefing = false,
    bool? briefingLoading,
    String? threadId,
    bool clearThread = false,
    List<AssistantTurn>? pastTurns,
    String? liveText,
    bool clearLiveText = false,
    bool? threadLoading,
    bool bumpSent = false,
  }) {
    final newError = clearError ? null : (error ?? this.error);
    return AssistantState(
      bootstrapLoading: bootstrapLoading ?? this.bootstrapLoading,
      bootstrap: bootstrap ?? this.bootstrap,
      bootstrapError: clearBootstrapError
          ? null
          : (bootstrapError ?? this.bootstrapError),
      selectedKind: clearSelectedKind
          ? null
          : (selectedKind ?? this.selectedKind),
      phase: phase ?? this.phase,
      recordingSeconds: recordingSeconds ?? this.recordingSeconds,
      cards: clearCards ? const [] : (cards ?? this.cards),
      error: newError,
      errorSerial: error != null ? errorSerial + 1 : errorSerial,
      liveImages: liveImages ?? (clearSentImage ? const [] : this.liveImages),
      attachments: attachments ?? this.attachments,
      lastInputWasVoice: lastInputWasVoice ?? this.lastInputWasVoice,
      speakerPref: speakerPref ?? this.speakerPref,
      followUpIndex: clearFollowUp
          ? null
          : (followUpIndex ?? this.followUpIndex),
      briefing: clearBriefing ? null : (briefing ?? this.briefing),
      briefingLoading: briefingLoading ?? this.briefingLoading,
      threadId: clearThread ? null : (threadId ?? this.threadId),
      pastTurns: pastTurns ?? this.pastTurns,
      liveText: clearLiveText ? null : (liveText ?? this.liveText),
      threadLoading: threadLoading ?? this.threadLoading,
      sentSerial: bumpSent ? sentSerial + 1 : sentSerial,
    );
  }
}

final assistantNotifierProvider =
    StateNotifierProvider.autoDispose<AssistantNotifier, AssistantState>((ref) {
      return AssistantNotifier(
        ref.watch(assistantRepositoryProvider),
        speech: ref.watch(assistantSpeechProvider),
        speakerStore: ref.watch(assistantSpeakerStoreProvider),
      );
    });

class AssistantNotifier extends StateNotifier<AssistantState> {
  AssistantNotifier(
    this._repository, {
    bool loadOnCreate = true,
    AssistantSpeech? speech,
    AssistantSpeakerStore? speakerStore,
  }) : _speech = speech,
       _speakerStore = speakerStore,
       super(const AssistantState()) {
    _speakerReady = _loadSpeakerPref();
    if (loadOnCreate) loadBootstrap();
  }

  final AssistantRepository _repository;
  final AssistantSpeech? _speech;
  final AssistantSpeakerStore? _speakerStore;
  late final Future<void> _speakerReady;
  Future<void> _speaking = Future<void>.value();
  int _speechToken = 0;
  AudioRecorder? _recorder;
  Timer? _ticker;
  bool _stopping = false;

  /// The screen's typed text, so a recording that stops by itself at the time
  /// limit sends it too (like the stop button does).
  String Function()? typedTextSource;

  AudioRecorder get _audio => _recorder ??= AudioRecorder();

  // ── Bootstrap ───────────────────────────────────────────────────────────

  Future<void> loadBootstrap() async {
    state = state.copyWith(bootstrapLoading: true, clearBootstrapError: true);
    try {
      final boot = await _repository.bootstrap();
      if (!mounted) return;
      final kind = state.selectedKind;
      state = AssistantState(
        bootstrapLoading: false,
        bootstrap: boot,
        selectedKind: kind != null && boot.allowedKinds.contains(kind)
            ? kind
            : null,
        phase: state.phase,
        cards: state.cards,
        errorSerial: state.errorSerial,
        liveImages: state.liveImages,
        attachments: state.attachments,
        lastInputWasVoice: state.lastInputWasVoice,
        speakerPref: state.speakerPref,
        followUpIndex: state.followUpIndex,
        briefing: state.briefing,
        briefingLoading: state.briefingLoading,
        threadId: state.threadId,
        pastTurns: state.pastTurns,
        liveText: state.liveText,
        threadLoading: state.threadLoading,
        sentSerial: state.sentSerial,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(bootstrapLoading: false, bootstrapError: e);
    }
  }

  void selectKind(String? kind) {
    state = kind == null
        ? state.copyWith(clearSelectedKind: true)
        : state.copyWith(selectedKind: kind);
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  // ── Voice ───────────────────────────────────────────────────────────────

  Future<bool> _ensureMicPermission() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final status = await Permission.microphone.request();
      return status.isGranted;
    }
    return _audio.hasPermission();
  }

  Future<void> startRecording() => _startRecording();

  /// Records a spoken reply to card [index]'s question, or a spoken edit of
  /// its draft (Version 3). The other cards stay as they are.
  Future<void> startFollowUpRecording(int index) {
    if (state.phase == AssistantPhase.recording || state.isBusy) {
      return Future<void>.value();
    }
    if (_followUpTarget(index) == null) return Future<void>.value();
    return _startRecording(followUpIndex: index);
  }

  Future<void> _startRecording({int? followUpIndex}) async {
    if (followUpIndex == null && !state.acceptsInput) return;
    stopSpeaking();
    try {
      if (!await _ensureMicPermission()) {
        _fail(AssistantLocalError.micPermissionDenied);
        return;
      }
      final path = await newAssistantRecordingPath();
      final config = kIsWeb
          // Browsers record WAV through the plugin's PCM path: 16 kHz mono
          // keeps two minutes under 4 MB.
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
      if (!mounted) return;
      _stopping = false;
      state = state.copyWith(
        phase: AssistantPhase.recording,
        recordingSeconds: 0,
        clearError: true,
        clearBriefing: followUpIndex == null,
        followUpIndex: followUpIndex,
        clearFollowUp: followUpIndex == null,
      );
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || state.phase != AssistantPhase.recording) return;
        final next = state.recordingSeconds + 1;
        state = state.copyWith(recordingSeconds: next);
        if (next >= state.maxAudioSeconds) {
          final text = state.followUpIndex == null
              ? typedTextSource?.call().trim()
              : null;
          stopRecordingAndSend(text: (text ?? '').isEmpty ? null : text);
        }
      });
    } catch (e) {
      _fail(AssistantLocalError.recordingFailed);
    }
  }

  /// Stops the mic and sends the note together with any [text] typed.
  Future<void> stopRecordingAndSend({String? text}) async {
    if (state.phase != AssistantPhase.recording || _stopping) return;
    _stopping = true;
    _ticker?.cancel();
    final seconds = state.recordingSeconds;
    final followUp = state.followUpIndex;
    String? location;
    try {
      location = await _audio.stop();
    } catch (_) {
      location = null;
    }
    if (!mounted) return;
    if (location == null || (location.isEmpty && !kIsWeb)) {
      _stopRecordingState();
      _fail(AssistantLocalError.recordingFailed);
      return;
    }
    if (seconds < 1) {
      await discardAssistantRecording(location);
      if (!mounted) return;
      _stopRecordingState();
      _fail(AssistantLocalError.recordingTooShort);
      return;
    }
    Uint8List bytes;
    try {
      bytes = await readAssistantRecording(location);
    } catch (_) {
      bytes = Uint8List(0);
    }
    if (!mounted) return;
    if (bytes.isEmpty) {
      _stopRecordingState();
      _fail(AssistantLocalError.recordingEmpty);
      return;
    }
    if (bytes.length > kAssistantMaxAudioBytes) {
      _stopRecordingState();
      _fail(AssistantLocalError.audioTooLarge);
      return;
    }
    await _interpret(
      text: text,
      audioData: base64Encode(bytes),
      audioMime: kIsWeb ? 'audio/wav' : 'audio/mp4',
      followUpIndex: followUp,
      photos: followUp == null ? state.attachments : const [],
    );
  }

  /// Back to the phase the cards are in (idle without any), and forgets a
  /// follow-up target.
  void _stopRecordingState() {
    state = state.copyWith(
      phase: _phaseFor(state.cards),
      recordingSeconds: 0,
      clearFollowUp: true,
    );
  }

  /// Runs the voice path without a microphone (tests only).
  @visibleForTesting
  Future<void> debugSendVoice({String? text, int? followUpIndex}) => _interpret(
    text: text,
    audioData: 'AAAA',
    audioMime: 'audio/mp4',
    followUpIndex: followUpIndex,
    photos: followUpIndex == null ? state.attachments : const [],
  );

  Future<void> cancelRecording() async {
    if (state.phase != AssistantPhase.recording) return;
    _ticker?.cancel();
    try {
      await _audio.cancel();
    } catch (_) {}
    if (!mounted) return;
    _stopRecordingState();
  }

  // ── Text / photo ────────────────────────────────────────────────────────

  Future<void> sendText(String text) async {
    if (!state.acceptsInput) return;
    if (text.trim().isEmpty && state.attachments.isEmpty) {
      _fail(AssistantLocalError.nothingToSend);
      return;
    }
    await _interpret(text: text, photos: state.attachments);
  }

  /// Adds photos to the tray (up to [kAssistantMaxPhotos]); nothing is sent.
  /// Returns false when some were dropped (too large / over the limit).
  bool addPhotos(List<AssistantPhoto> photos) {
    var ok = true;
    final tray = [...state.attachments];
    for (final photo in photos) {
      if (photo.bytes.isEmpty) {
        _fail(AssistantLocalError.imageEmpty);
        ok = false;
        continue;
      }
      if (photo.bytes.length > kAssistantMaxImageBytes) {
        _fail(AssistantLocalError.imageTooLarge);
        ok = false;
        continue;
      }
      if (tray.length >= kAssistantMaxPhotos) {
        ok = false;
        break;
      }
      tray.add(photo);
    }
    state = state.copyWith(attachments: tray);
    return ok;
  }

  void removePhoto(int index) {
    if (index < 0 || index >= state.attachments.length) return;
    final tray = [...state.attachments]..removeAt(index);
    state = state.copyWith(attachments: tray);
  }

  /// A typed reply to card [index]'s question, or a typed edit of its draft.
  Future<void> sendFollowUpText(int index, String text) async {
    if (state.isBusy || state.phase == AssistantPhase.recording) return;
    if (_followUpTarget(index) == null) return;
    if (text.trim().isEmpty) {
      _fail(AssistantLocalError.nothingToSend);
      return;
    }
    await _interpret(text: text, followUpIndex: index);
  }

  /// A photo sent on its own (with the tray's photos and [text]).
  Future<void> sendImage(Uint8List bytes, {String? mime, String? text}) async {
    if (!state.acceptsInput) return;
    if (bytes.isEmpty) {
      _fail(AssistantLocalError.imageEmpty);
      return;
    }
    if (bytes.length > kAssistantMaxImageBytes) {
      _fail(AssistantLocalError.imageTooLarge);
      return;
    }
    await _interpret(
      text: text,
      photos: [
        ...state.attachments,
        AssistantPhoto(bytes: bytes, mime: mime ?? 'image/jpeg'),
      ].take(kAssistantMaxPhotos).toList(),
    );
  }

  Future<void> _interpret({
    String? text,
    String? audioData,
    String? audioMime,
    String? imageData,
    String? imageMime,
    String? kind,
    int? followUpIndex,
    List<AssistantPhoto> photos = const [],
  }) async {
    if (followUpIndex != null) {
      await _interpretFollowUp(
        followUpIndex,
        text: text,
        audioData: audioData,
        audioMime: audioMime,
      );
      return;
    }
    stopSpeaking();
    // The finished exchange stays on screen as history; the new message
    // continues the same conversation.
    final before = state;
    final past = _archivedTurns();
    final typed = text?.trim() ?? '';
    state = state.copyWith(
      phase: AssistantPhase.sending,
      clearError: true,
      pastTurns: past,
      clearCards: true,
      clearSentImage: true,
      liveImages: [for (final p in photos) p.bytes],
      clearBriefing: true,
      clearFollowUp: true,
      lastInputWasVoice: audioData != null,
      liveText: typed,
      clearLiveText: typed.isEmpty,
    );
    try {
      final result = await _repository.interpret(
        text: text,
        audioData: audioData,
        audioMime: audioMime,
        // Photo 1 travels as image_data (a pre-v8 server reads only that);
        // photos 2..4 go in `images`.
        imageData: photos.isEmpty
            ? imageData
            : base64Encode(photos.first.bytes),
        imageMime: photos.isEmpty ? imageMime : photos.first.mime,
        images: photos.length < 2
            ? null
            : [
                for (final p in photos.skip(1))
                  AssistantImageInput(
                    data: base64Encode(p.bytes),
                    mime: p.mime,
                  ),
              ],
        // A photo alone is an invoice unless the user picked a mode.
        kind:
            kind ??
            state.selectedKind ??
            (photos.isNotEmpty &&
                    (text ?? '').trim().isEmpty &&
                    audioData == null
                ? AssistantKind.purchaseInvoice
                : null),
        thread: state.threadId,
      );
      if (!mounted) return;
      final cards = [for (final action in result.allActions) _cardFor(action)];
      state = state.copyWith(
        cards: cards,
        phase: _phaseFor(cards),
        threadId: result.thread,
        attachments: const [],
        bumpSent: true,
      );
      await _speakerReady;
      if (!mounted) return;
      if (state.speakerOn) {
        _speaking = _speakAll([for (final card in cards) ?card.result.spoken]);
      }
    } catch (e) {
      if (!mounted) return;
      // Nothing was delivered: the screen goes back as it was, with the typed
      // text and the photos still there to send again.
      state = state.copyWith(
        phase: before.phase == AssistantPhase.recording
            ? _phaseFor(before.cards)
            : before.phase,
        pastTurns: before.pastTurns,
        cards: before.cards,
        liveImages: before.liveImages,
        liveText: before.liveText,
        clearLiveText: before.liveText == null,
        briefing: before.briefing,
        clearBriefing: before.briefing == null,
        lastInputWasVoice: before.lastInputWasVoice,
      );
      _fail(e);
    }
  }

  // ── Conversation ────────────────────────────────────────────────────────

  /// Turns the live exchange into read-only history entries (none when the
  /// screen shows no exchange).
  List<AssistantTurn> _archivedTurns() {
    if (state.cards.isEmpty) return state.pastTurns;
    final first = state.cards.first.result;
    final typed = state.liveText;
    final spoken = first.transcript;
    final turns = <AssistantTurn>[];
    for (var i = 0; i < state.cards.length; i++) {
      final card = state.cards[i];
      final status = switch (card.status) {
        AssistantCardStatus.answered =>
          card.result.isFailed && !card.result.hasDraft
              ? AssistantTurnStatus.failed
              : AssistantTurnStatus.answered,
        AssistantCardStatus.confirmed => AssistantTurnStatus.confirmed,
        AssistantCardStatus.discarded => AssistantTurnStatus.discarded,
        _ => AssistantTurnStatus.open,
      };
      turns.add(
        AssistantTurn(
          result: card.result,
          status: status,
          confirmResult: card.confirmResult,
          userText: (typed != null && typed.isNotEmpty) ? typed : null,
          transcript: spoken,
          voice: state.lastInputWasVoice || spoken != null,
          imageCount: i == 0
              ? (state.liveImages.length > first.imageCount
                    ? state.liveImages.length
                    : first.imageCount)
              : 0,
          images: i == 0 ? state.liveImages : const [],
          showUser: i == 0,
        ),
      );
    }
    return [...state.pastTurns, ...turns];
  }

  /// Back to an empty screen: a brand-new conversation.
  void newConversation() {
    stopSpeaking();
    state = state.copyWith(
      phase: AssistantPhase.idle,
      recordingSeconds: 0,
      clearCards: true,
      clearError: true,
      clearSentImage: true,
      clearBriefing: true,
      clearFollowUp: true,
      clearThread: true,
      clearLiveText: true,
      pastTurns: const [],
      attachments: const [],
      threadLoading: false,
    );
  }

  /// Opens a conversation from the history: its last unfinished draft(s)
  /// become the live exchange, everything else is read-only history.
  Future<void> openThread(String thread) async {
    final id = thread.trim();
    if (id.isEmpty) return;
    // An open draft or a running request is not abandoned silently.
    if (state.isBusy ||
        state.phase == AssistantPhase.recording ||
        state.phase == AssistantPhase.draft ||
        state.threadLoading) {
      return;
    }
    stopSpeaking();
    state = state.copyWith(threadLoading: true, clearError: true);
    try {
      final detail = await _repository.getThread(id);
      if (!mounted) return;
      final turns = detail.turns;
      // The trailing run of unfinished drafts of the same note is live.
      var liveFrom = turns.length;
      for (var i = turns.length - 1; i >= 0; i--) {
        final t = turns[i];
        if (!t.hasDraft || t.isDiscarded || t.isConfirmed) break;
        final last = turns[turns.length - 1];
        final sameNote =
            i == turns.length - 1 ||
            (last.batch != null && last.batch == t.batch);
        if (!sameNote) break;
        liveFrom = i;
      }
      final past = <AssistantTurn>[];
      for (var i = 0; i < liveFrom; i++) {
        past.add(
          AssistantTurn.fromResult(
            turns[i],
            showUser: !_sameMessageAsPrevious(turns, i),
          ),
        );
      }
      final live = [for (var i = liveFrom; i < turns.length; i++) turns[i]];
      final cards = [for (final r in live) _cardFor(r)];
      final first = live.isEmpty ? null : live.first;
      // Swap only now that everything loaded.
      state = state.copyWith(
        pastTurns: past,
        cards: cards,
        phase: _phaseFor(cards),
        clearSentImage: true,
        clearBriefing: true,
        clearFollowUp: true,
        attachments: const [],
        threadId: detail.thread.isEmpty ? id : detail.thread,
        liveText: first?.inputText,
        clearLiveText: first?.inputText == null,
        lastInputWasVoice:
            first != null &&
            (first.inputText ?? '').isEmpty &&
            first.transcript != null,
        threadLoading: false,
      );
    } catch (e) {
      if (!mounted) return;
      // The current conversation stays exactly as it was.
      state = state.copyWith(threadLoading: false);
      _fail(e);
    }
  }

  static bool _sameMessageAsPrevious(
    List<AssistantInterpretResult> turns,
    int i,
  ) {
    if (i == 0) return false;
    final a = turns[i - 1];
    final b = turns[i];
    // The extra actions of one note are created seconds later than the
    // first; `batch` (the first request's name) ties them together.
    final batch = b.batch;
    return batch != null && (batch == a.batch || batch == a.request);
  }

  /// "Open" on an unfinished draft of the history: it becomes the live
  /// exchange again (the current one, if finished, goes to the history).
  void reopenTurn(int index) {
    if (index < 0 || index >= state.pastTurns.length) return;
    if (!state.acceptsInput) return;
    final turn = state.pastTurns[index];
    if (turn.status != AssistantTurnStatus.open || !turn.result.hasDraft) {
      return;
    }
    final archived = _archivedTurns();
    // The turn moved by one place if the live exchange was appended after it
    // (it was: appended at the end), so the index is unchanged.
    final past = [...archived]..removeAt(index);
    final cards = [_cardFor(turn.result)];
    state = state.copyWith(
      pastTurns: past,
      cards: cards,
      phase: _phaseFor(cards),
      liveText: turn.userText,
      clearLiveText: turn.userText == null,
      lastInputWasVoice: turn.voice,
      clearSentImage: true,
      clearBriefing: true,
    );
  }

  // ── Cards ───────────────────────────────────────────────────────────────

  // ── Follow-ups, deep link, briefing ─────────────────────────────────────

  /// A fresh card for one action of the server's reply.
  static AssistantCard _cardFor(AssistantInterpretResult action) {
    if (action.isConfirmed && !action.hasDraft) {
      return AssistantCard(
        result: action,
        status: AssistantCardStatus.confirmed,
        confirmResult: AssistantConfirmResult(
          ok: true,
          request: action.request,
          kind: action.kind,
          resultDoctype: action.resultDoctype,
          resultName: action.resultName,
          message: action.answer,
          alreadyConfirmed: true,
        ),
      );
    }
    return action.hasDraft
        ? AssistantCard(
            result: action,
            status: AssistantCardStatus.draft,
            draft: action.draft,
          )
        : AssistantCard(result: action, status: AssistantCardStatus.answered);
  }

  /// The card [index] when a voice reply / edit may target it: still open
  /// (a draft, or an answer that asks a question) and a real request.
  AssistantCard? _followUpTarget(int index) {
    if (index < 0 || index >= state.cards.length) return null;
    final card = state.cards[index];
    if (card.result.request.isEmpty) return null;
    final open =
        card.status == AssistantCardStatus.draft ||
        (card.status == AssistantCardStatus.answered &&
            card.result.askBack != null);
    return open ? card : null;
  }

  /// Sends a reply / voice edit for card [index] with `follow_up_of`, and puts
  /// the revised action in the same place. No other card is touched.
  Future<void> _interpretFollowUp(
    int index, {
    String? text,
    String? audioData,
    String? audioMime,
  }) async {
    final target = _followUpTarget(index);
    if (target == null) {
      _stopRecordingState();
      return;
    }
    final request = target.result.request;
    stopSpeaking();
    state = state.copyWith(
      phase: AssistantPhase.sending,
      clearError: true,
      followUpIndex: index,
      lastInputWasVoice: audioData != null,
    );
    try {
      final result = await _repository.interpret(
        text: text,
        audioData: audioData,
        audioMime: audioMime,
        followUpOf: request,
        thread: state.threadId,
      );
      if (!mounted) return;
      final cards = [...state.cards];
      if (index < cards.length && cards[index].result.request == request) {
        cards[index] = _cardFor(result);
      }
      state = state.copyWith(
        cards: cards,
        phase: _phaseFor(cards),
        clearFollowUp: true,
      );
      await _speakerReady;
      if (!mounted) return;
      final spoken = result.spoken;
      if (state.speakerOn && spoken != null) {
        _speaking = _speakAll([spoken]);
      }
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        phase: _phaseFor(state.cards),
        clearFollowUp: true,
      );
      _fail(e);
    }
  }

  /// Opens one of the user's own requests (the WhatsApp link): a draft is
  /// shown to review and confirm, an answer as an answer.
  Future<void> loadRequest(String request) async {
    final name = request.trim();
    if (name.isEmpty) return;
    stopSpeaking();
    state = state.copyWith(
      phase: AssistantPhase.sending,
      clearError: true,
      clearCards: true,
      clearSentImage: true,
      clearBriefing: true,
      clearFollowUp: true,
      clearLiveText: true,
      pastTurns: const [],
      clearThread: true,
    );
    try {
      final result = await _repository.getRequest(name);
      if (!mounted) return;
      if (result.isDiscarded) {
        state = state.copyWith(phase: AssistantPhase.idle);
        _fail(AssistantLocalError.requestClosed);
        return;
      }
      final cards = [for (final action in result.allActions) _cardFor(action)];
      state = state.copyWith(
        cards: cards,
        phase: _phaseFor(cards),
        threadId: result.thread,
        liveText: result.inputText,
        clearLiveText: result.inputText == null,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(phase: AssistantPhase.idle);
      _fail(e);
    }
  }

  /// The "Briefing" chip: loads the morning briefing, shows its sections and
  /// reads the summary unless the user switched the speaker off.
  Future<void> loadBriefing() async {
    if (state.briefingLoading || !state.acceptsInput) return;
    stopSpeaking();
    state = state.copyWith(briefingLoading: true, clearError: true);
    try {
      final briefing = await _repository.briefing();
      if (!mounted) return;
      state = state.copyWith(briefing: briefing, briefingLoading: false);
      await _speakerReady;
      if (!mounted) return;
      final say = briefing.say;
      if (say != null && state.speakerPref != false) {
        _speaking = _speakAll([say]);
      }
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(briefingLoading: false);
      _fail(e);
    }
  }

  void closeBriefing() {
    stopSpeaking();
    state = state.copyWith(clearBriefing: true);
  }

  // ── Cards ───────────────────────────────────────────────────────────────

  static AssistantPhase _phaseFor(List<AssistantCard> cards) {
    if (cards.any((c) => c.status == AssistantCardStatus.confirming)) {
      return AssistantPhase.confirming;
    }
    if (cards.any((c) => c.status == AssistantCardStatus.draft)) {
      return AssistantPhase.draft;
    }
    if (cards.any((c) => c.status == AssistantCardStatus.confirmed)) {
      return AssistantPhase.done;
    }
    if (cards.any((c) => c.status == AssistantCardStatus.answered)) {
      return AssistantPhase.answer;
    }
    return AssistantPhase.idle;
  }

  /// Replaces card [index] (only while it is still the card for [request]:
  /// the screen may have been reset meanwhile) and re-derives the phase.
  void _patchCard(
    int index,
    String request,
    AssistantCard Function(AssistantCard card) change, {
    bool clearError = false,
  }) {
    if (!mounted) return;
    final cards = [...state.cards];
    if (index < 0 || index >= cards.length) return;
    if (cards[index].result.request != request) return;
    cards[index] = change(cards[index]);
    // A mic that is open (or a reply on its way) for another card keeps the
    // screen's phase; editing a card must not end it.
    final keep =
        state.followUpIndex != null &&
        (state.phase == AssistantPhase.recording ||
            state.phase == AssistantPhase.sending);
    state = state.copyWith(
      cards: cards,
      phase: keep ? state.phase : _phaseFor(cards),
      clearError: clearError,
    );
  }

  AssistantCard? _cardAt(int index, AssistantCardStatus status) {
    if (index < 0 || index >= state.cards.length) return null;
    final card = state.cards[index];
    return card.status == status ? card : null;
  }

  void updateDraft(AssistantDraft draft, {int index = 0}) {
    final card = _cardAt(index, AssistantCardStatus.draft);
    if (card == null) return;
    _patchCard(index, card.result.request, (c) => c.copyWith(draft: draft));
  }

  /// Confirms card [index] only; the other cards stay as they are.
  Future<void> confirm({int index = 0}) async {
    if (state.followUpIndex == index) return;
    final card = _cardAt(index, AssistantCardStatus.draft);
    final draft = card?.draft;
    if (card == null || draft == null) return;
    if (!draft.isComplete) {
      _fail(AssistantLocalError.draftIncomplete);
      return;
    }
    final request = card.result.request;
    _patchCard(
      index,
      request,
      (c) => c.copyWith(status: AssistantCardStatus.confirming),
      clearError: true,
    );
    try {
      final confirmed = await _repository.confirm(
        request: request,
        draft: draft,
      );
      _patchCard(
        index,
        request,
        (c) => c.copyWith(
          status: AssistantCardStatus.confirmed,
          confirmResult: confirmed,
          clearConfirmError: true,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      // Back to the card, edits intact, so the user can fix and try again
      // (the server lets a Failed request be confirmed once more, G4).
      _patchCard(
        index,
        request,
        (c) => c.copyWith(status: AssistantCardStatus.draft, confirmError: e),
      );
      _fail(e);
      // An undo is refused when the target changed meanwhile; the server
      // refreshed the request's card, so show the new effect.
      if (draft is UndoDraft) await _reloadCard(index, request, e);
      // A production that failed on a shortage: the server stored a fresh plan
      // for the remaining lines; keep the user's edits and take only the plan.
      if (draft is ProductionDraft) await _refreshShortage(index, request);
    }
  }

  Future<void> _refreshShortage(int index, String request) async {
    try {
      final fresh = await _repository.getRequest(request);
      final fix = (fresh.draft is ProductionDraft)
          ? (fresh.draft as ProductionDraft).shortageFix
          : null;
      if (!mounted || fix == null || !fix.hasItems) return;
      final cards = [...state.cards];
      if (index >= cards.length || cards[index].result.request != request) {
        return;
      }
      final current = cards[index].draft;
      if (current is! ProductionDraft) return;
      cards[index] = cards[index].copyWith(
        draft: current.copyWith(shortageFix: fix.copyWith(enabled: false)),
      );
      state = state.copyWith(cards: cards, phase: _phaseFor(cards));
    } catch (_) {
      // The error is already shown; the card keeps what it has.
    }
  }

  Future<void> _reloadCard(int index, String request, Object error) async {
    try {
      final fresh = await _repository.getRequest(request);
      if (!mounted || !fresh.hasDraft) return;
      final cards = [...state.cards];
      if (index >= cards.length || cards[index].result.request != request) {
        return;
      }
      cards[index] = _cardFor(fresh).copyWith(confirmError: error);
      state = state.copyWith(cards: cards, phase: _phaseFor(cards));
    } catch (_) {
      // Keep the card as it is; the error is already shown.
    }
  }

  /// Discards card [index]; the last card to go resets the screen.
  Future<void> discard({int index = 0}) async {
    if (index < 0 || index >= state.cards.length) return;
    final card = state.cards[index];
    if (card.status == AssistantCardStatus.confirming ||
        state.phase == AssistantPhase.sending) {
      return;
    }
    final request = card.result.request;
    if (request.isNotEmpty && card.status == AssistantCardStatus.draft) {
      try {
        await _repository.discard(request);
      } catch (e) {
        if (!mounted) return;
        _fail(e);
        return;
      }
    }
    if (!mounted) return;
    _patchCard(
      index,
      request,
      (c) => c.copyWith(status: AssistantCardStatus.discarded),
    );
    final left = state.cards.where(
      (c) => c.status != AssistantCardStatus.discarded,
    );
    if (left.isEmpty) {
      // The conversation stays; only the live exchange goes (as a muted line).
      stopSpeaking();
      state = state.copyWith(
        pastTurns: _archivedTurns(),
        phase: AssistantPhase.idle,
        clearCards: true,
        clearSentImage: true,
        clearLiveText: true,
        clearFollowUp: true,
      );
    }
  }

  /// Back to an empty screen for the next request (a new conversation).
  void reset() => newConversation();

  // ── Spoken replies ──────────────────────────────────────────────────────

  Future<void> _loadSpeakerPref() async {
    final store = _speakerStore;
    if (store == null) return;
    final saved = await store.load();
    if (!mounted || saved == null) return;
    state = state.copyWith(speakerPref: saved);
  }

  /// The speaker toggle: remembered per device.
  Future<void> setSpeaker(bool on) async {
    state = state.copyWith(speakerPref: on);
    if (!on) stopSpeaking();
    await _speakerStore?.save(on);
  }

  Future<void> _speakAll(List<String> lines) async {
    final speech = _speech;
    if (speech == null) return;
    final token = ++_speechToken;
    for (final line in lines) {
      if (!mounted || token != _speechToken) return;
      await speech.speak(line);
    }
  }

  /// Stops whatever is being read (and what is still queued).
  void stopSpeaking() {
    _speechToken++;
    final speech = _speech;
    if (speech != null) unawaited(speech.stop());
  }

  /// Completes when the replies queued by the last request were read.
  @visibleForTesting
  Future<void> get speechIdle => _speaking;

  void _fail(Object error) {
    if (!mounted) return;
    state = state.copyWith(error: error);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _speechToken++;
    final speech = _speech;
    if (speech != null) unawaited(speech.stop());
    final recorder = _recorder;
    if (recorder != null) {
      // Fire and forget: a recording still open when the screen closes is
      // dropped, never sent.
      unawaited(() async {
        try {
          if (await recorder.isRecording()) await recorder.cancel();
        } catch (_) {}
        try {
          await recorder.dispose();
        } catch (_) {}
      }());
    }
    super.dispose();
  }
}
