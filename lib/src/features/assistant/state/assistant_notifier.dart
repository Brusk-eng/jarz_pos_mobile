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
    this.sentImage,
    this.lastInputWasVoice = false,
    this.speakerPref,
    this.followUpIndex,
    this.briefing,
    this.briefingLoading = false,
  });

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

  /// A thumbnail of the photo that was sent with the current request.
  final Uint8List? sentImage;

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
      phase == AssistantPhase.idle || phase == AssistantPhase.answer;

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
    Uint8List? sentImage,
    bool clearSentImage = false,
    bool? lastInputWasVoice,
    bool? speakerPref,
    int? followUpIndex,
    bool clearFollowUp = false,
    AssistantBriefing? briefing,
    bool clearBriefing = false,
    bool? briefingLoading,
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
      sentImage: clearSentImage ? null : (sentImage ?? this.sentImage),
      lastInputWasVoice: lastInputWasVoice ?? this.lastInputWasVoice,
      speakerPref: speakerPref ?? this.speakerPref,
      followUpIndex: clearFollowUp
          ? null
          : (followUpIndex ?? this.followUpIndex),
      briefing: clearBriefing ? null : (briefing ?? this.briefing),
      briefingLoading: briefingLoading ?? this.briefingLoading,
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
        sentImage: state.sentImage,
        lastInputWasVoice: state.lastInputWasVoice,
        speakerPref: state.speakerPref,
        followUpIndex: state.followUpIndex,
        briefing: state.briefing,
        briefingLoading: state.briefingLoading,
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
        clearCards: followUpIndex == null,
        clearSentImage: true,
        clearBriefing: followUpIndex == null,
        followUpIndex: followUpIndex,
        clearFollowUp: followUpIndex == null,
      );
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || state.phase != AssistantPhase.recording) return;
        final next = state.recordingSeconds + 1;
        state = state.copyWith(recordingSeconds: next);
        if (next >= state.maxAudioSeconds) stopRecordingAndSend();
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
    if (text.trim().isEmpty) {
      _fail(AssistantLocalError.nothingToSend);
      return;
    }
    await _interpret(text: text);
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

  /// A photo (purchase invoice). With the Auto chip it is sent as a purchase.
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
    state = state.copyWith(sentImage: bytes);
    await _interpret(
      text: text,
      imageData: base64Encode(bytes),
      imageMime: mime ?? 'image/jpeg',
      kind: state.selectedKind ?? AssistantKind.purchaseInvoice,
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
    final keepImage = imageData != null;
    stopSpeaking();
    state = state.copyWith(
      phase: AssistantPhase.sending,
      clearError: true,
      clearCards: true,
      clearSentImage: !keepImage,
      clearBriefing: true,
      clearFollowUp: true,
      lastInputWasVoice: audioData != null,
    );
    try {
      final result = await _repository.interpret(
        text: text,
        audioData: audioData,
        audioMime: audioMime,
        imageData: imageData,
        imageMime: imageMime,
        kind: kind ?? state.selectedKind,
      );
      if (!mounted) return;
      final cards = [for (final action in result.allActions) _cardFor(action)];
      state = state.copyWith(cards: cards, phase: _phaseFor(cards));
      await _speakerReady;
      if (!mounted) return;
      if (state.speakerOn) {
        _speaking = _speakAll([for (final card in cards) ?card.result.spoken]);
      }
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(phase: AssistantPhase.idle);
      _fail(e);
    }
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
      state = state.copyWith(cards: cards, phase: _phaseFor(cards));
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
    if (left.isEmpty) reset();
  }

  /// Back to an empty screen for the next request.
  void reset() {
    stopSpeaking();
    state = state.copyWith(
      phase: AssistantPhase.idle,
      recordingSeconds: 0,
      clearCards: true,
      clearError: true,
      clearSentImage: true,
      clearBriefing: true,
      clearFollowUp: true,
    );
  }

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
