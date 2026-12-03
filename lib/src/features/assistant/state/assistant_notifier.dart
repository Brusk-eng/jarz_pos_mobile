import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../../pos/state/pos_notifier.dart';
import '../data/assistant_audio_file.dart';
import '../data/assistant_models.dart';
import '../data/assistant_repository.dart';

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
}

/// Decoded upload caps from the contract.
const int kAssistantMaxAudioBytes = 14 * 1024 * 1024;
const int kAssistantMaxImageBytes = 8 * 1024 * 1024;

@immutable
class AssistantState {
  const AssistantState({
    this.bootstrapLoading = true,
    this.bootstrap,
    this.bootstrapError,
    this.selectedKind,
    this.posProfile,
    this.phase = AssistantPhase.idle,
    this.recordingSeconds = 0,
    this.result,
    this.draft,
    this.confirmResult,
    this.confirmError,
    this.error,
    this.errorSerial = 0,
    this.sentImage,
  });

  final bool bootstrapLoading;
  final AssistantBootstrap? bootstrap;
  final Object? bootstrapError;

  /// The kind chip; null = Auto (the model decides).
  final String? selectedKind;
  final String? posProfile;
  final AssistantPhase phase;
  final int recordingSeconds;
  final AssistantInterpretResult? result;

  /// The draft as the user has edited it (starts as [result]'s draft).
  final AssistantDraft? draft;
  final AssistantConfirmResult? confirmResult;

  /// Why the last confirm failed (G4). While set, the card stays editable,
  /// shows this reason and offers "Try again"; confirming again sends the
  /// edited draft for the same request.
  final Object? confirmError;

  bool get confirmFailed => confirmError != null;

  /// The last failure: an [AssistantLocalError] or a network/server error.
  final Object? error;

  /// Bumped on every new [error], so the screen shows each one once.
  final int errorSerial;

  /// A thumbnail of the photo that was sent with the current request.
  final Uint8List? sentImage;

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
    String? posProfile,
    AssistantPhase? phase,
    int? recordingSeconds,
    AssistantInterpretResult? result,
    bool clearResult = false,
    AssistantDraft? draft,
    bool clearDraft = false,
    AssistantConfirmResult? confirmResult,
    bool clearConfirmResult = false,
    Object? confirmError,
    bool clearConfirmError = false,
    Object? error,
    bool clearError = false,
    Uint8List? sentImage,
    bool clearSentImage = false,
  }) {
    final newError = clearError ? null : (error ?? this.error);
    return AssistantState(
      bootstrapLoading: bootstrapLoading ?? this.bootstrapLoading,
      bootstrap: bootstrap ?? this.bootstrap,
      bootstrapError: clearBootstrapError
          ? null
          : (bootstrapError ?? this.bootstrapError),
      selectedKind:
          clearSelectedKind ? null : (selectedKind ?? this.selectedKind),
      posProfile: posProfile ?? this.posProfile,
      phase: phase ?? this.phase,
      recordingSeconds: recordingSeconds ?? this.recordingSeconds,
      result: clearResult ? null : (result ?? this.result),
      draft: clearDraft ? null : (draft ?? this.draft),
      confirmResult:
          clearConfirmResult ? null : (confirmResult ?? this.confirmResult),
      confirmError:
          clearConfirmError ? null : (confirmError ?? this.confirmError),
      error: newError,
      errorSerial: error != null ? errorSerial + 1 : errorSerial,
      sentImage: clearSentImage ? null : (sentImage ?? this.sentImage),
    );
  }
}

final assistantNotifierProvider =
    StateNotifierProvider.autoDispose<AssistantNotifier, AssistantState>(
  (ref) {
    // Start on the branch the POS is open on, when it is one of the user's.
    final selected = ref.read(
      posNotifierProvider.select((s) => s.selectedProfile?['name'] as String?),
    );
    return AssistantNotifier(
      ref.watch(assistantRepositoryProvider),
      preferredProfile: selected,
    );
  },
);

class AssistantNotifier extends StateNotifier<AssistantState> {
  AssistantNotifier(
    this._repository, {
    bool loadOnCreate = true,
    String? preferredProfile,
  }) : super(const AssistantState()) {
    if (loadOnCreate) loadBootstrap(preferredProfile: preferredProfile);
  }

  final AssistantRepository _repository;
  AudioRecorder? _recorder;
  Timer? _ticker;
  bool _stopping = false;

  AudioRecorder get _audio => _recorder ??= AudioRecorder();

  // ── Bootstrap ───────────────────────────────────────────────────────────

  Future<void> loadBootstrap({String? preferredProfile}) async {
    state = state.copyWith(bootstrapLoading: true, clearBootstrapError: true);
    try {
      final boot = await _repository.bootstrap();
      if (!mounted) return;
      final names = boot.posProfiles.map((p) => p.name).toList();
      String? profile = state.posProfile;
      if (profile == null || !names.contains(profile)) {
        profile = preferredProfile != null && names.contains(preferredProfile)
            ? preferredProfile
            : (names.isNotEmpty ? names.first : null);
      }
      final kind = state.selectedKind;
      state = AssistantState(
        bootstrapLoading: false,
        bootstrap: boot,
        selectedKind:
            kind != null && boot.allowedKinds.contains(kind) ? kind : null,
        posProfile: profile,
        phase: state.phase,
        result: state.result,
        draft: state.draft,
        confirmResult: state.confirmResult,
        confirmError: state.confirmError,
        errorSerial: state.errorSerial,
        sentImage: state.sentImage,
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

  void selectPosProfile(String profile) {
    state = state.copyWith(posProfile: profile);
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

  Future<void> startRecording() async {
    if (!state.acceptsInput) return;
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
        clearResult: true,
        clearDraft: true,
        clearConfirmError: true,
        clearSentImage: true,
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
    String? location;
    try {
      location = await _audio.stop();
    } catch (_) {
      location = null;
    }
    if (!mounted) return;
    if (location == null || (location.isEmpty && !kIsWeb)) {
      state = state.copyWith(phase: AssistantPhase.idle);
      _fail(AssistantLocalError.recordingFailed);
      return;
    }
    if (seconds < 1) {
      await discardAssistantRecording(location);
      if (!mounted) return;
      state = state.copyWith(phase: AssistantPhase.idle);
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
      state = state.copyWith(phase: AssistantPhase.idle);
      _fail(AssistantLocalError.recordingEmpty);
      return;
    }
    if (bytes.length > kAssistantMaxAudioBytes) {
      state = state.copyWith(phase: AssistantPhase.idle);
      _fail(AssistantLocalError.audioTooLarge);
      return;
    }
    await _interpret(
      text: text,
      audioData: base64Encode(bytes),
      audioMime: kIsWeb ? 'audio/wav' : 'audio/mp4',
    );
  }

  Future<void> cancelRecording() async {
    if (state.phase != AssistantPhase.recording) return;
    _ticker?.cancel();
    try {
      await _audio.cancel();
    } catch (_) {}
    if (!mounted) return;
    state = state.copyWith(phase: AssistantPhase.idle, recordingSeconds: 0);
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

  /// A photo (purchase invoice). With the Auto chip it is sent as a purchase.
  Future<void> sendImage(
    Uint8List bytes, {
    String? mime,
    String? text,
  }) async {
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
  }) async {
    final keepImage = imageData != null;
    state = state.copyWith(
      phase: AssistantPhase.sending,
      clearError: true,
      clearResult: true,
      clearDraft: true,
      clearConfirmResult: true,
      clearConfirmError: true,
      clearSentImage: !keepImage,
    );
    try {
      final result = await _repository.interpret(
        text: text,
        audioData: audioData,
        audioMime: audioMime,
        imageData: imageData,
        imageMime: imageMime,
        kind: kind ?? state.selectedKind,
        posProfile: state.posProfile,
      );
      if (!mounted) return;
      state = state.copyWith(
        phase: result.hasDraft ? AssistantPhase.draft : AssistantPhase.answer,
        result: result,
        draft: result.draft,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(phase: AssistantPhase.idle);
      _fail(e);
    }
  }

  // ── Draft ───────────────────────────────────────────────────────────────

  void updateDraft(AssistantDraft draft) {
    if (state.phase != AssistantPhase.draft) return;
    state = state.copyWith(draft: draft);
  }

  Future<void> confirm() async {
    final result = state.result;
    final draft = state.draft;
    if (state.phase != AssistantPhase.draft || result == null || draft == null) {
      return;
    }
    if (!draft.isComplete) {
      _fail(AssistantLocalError.draftIncomplete);
      return;
    }
    state = state.copyWith(phase: AssistantPhase.confirming, clearError: true);
    try {
      final confirmed =
          await _repository.confirm(request: result.request, draft: draft);
      if (!mounted) return;
      state = state.copyWith(
        phase: AssistantPhase.done,
        confirmResult: confirmed,
        clearConfirmError: true,
      );
    } catch (e) {
      if (!mounted) return;
      // Back to the card, edits intact, so the user can fix and try again
      // (the server lets a Failed request be confirmed once more, G4).
      state = state.copyWith(phase: AssistantPhase.draft, confirmError: e);
      _fail(e);
    }
  }

  Future<void> discard() async {
    final request = state.result?.request;
    if (state.isBusy) return;
    if (request != null &&
        request.isNotEmpty &&
        state.phase == AssistantPhase.draft) {
      try {
        await _repository.discard(request);
      } catch (e) {
        if (!mounted) return;
        _fail(e);
        return;
      }
    }
    if (!mounted) return;
    reset();
  }

  /// Back to an empty screen for the next request.
  void reset() {
    state = state.copyWith(
      phase: AssistantPhase.idle,
      recordingSeconds: 0,
      clearResult: true,
      clearDraft: true,
      clearConfirmResult: true,
      clearConfirmError: true,
      clearError: true,
      clearSentImage: true,
    );
  }

  void _fail(Object error) {
    if (!mounted) return;
    state = state.copyWith(error: error);
  }

  @override
  void dispose() {
    _ticker?.cancel();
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
