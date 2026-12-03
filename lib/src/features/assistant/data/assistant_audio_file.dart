import 'dart:typed_data';

import 'assistant_audio_file_io.dart'
    if (dart.library.js_interop) 'assistant_audio_file_web.dart' as impl;

/// Where the recorder writes a voice note: a fresh temp `.m4a` on
/// Android/iOS. On web the record plugin ignores the path and keeps the
/// recording in memory, so an empty string is returned.
Future<String> newAssistantRecordingPath() => impl.newRecordingPath();

/// The bytes of a finished recording. [location] is what the recorder's
/// `stop()` returned: a file path on Android/iOS (deleted after reading) or a
/// blob URL on web (revoked after reading).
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
