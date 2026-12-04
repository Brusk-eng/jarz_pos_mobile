import 'dart:typed_data';

import 'assistant_audio_io.dart'
    if (dart.library.js_interop) 'assistant_audio_web.dart'
    as impl;

/// Where the recorder writes a voice note: a fresh temp `.m4a` on
/// Android/iOS; on web the record plugin keeps it in memory (empty path).
Future<String> newAssistantRecordingPath() => impl.newRecordingPath();

/// The bytes of a finished recording (file deleted / blob revoked after).
Future<Uint8List> readAssistantRecording(String location) =>
    impl.readRecording(location);

/// Drops a recording that will not be sent (cancelled, too short).
Future<void> discardAssistantRecording(String location) async {
  try {
    await impl.discardRecording(location);
  } catch (_) {
    // A leftover temp file or blob is harmless.
  }
}
