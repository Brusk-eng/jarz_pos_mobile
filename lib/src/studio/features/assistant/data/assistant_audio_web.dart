import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<String> newRecordingPath() async => '';

/// Fetches the blob URL the record plugin returned, then revokes it.
Future<Uint8List> readRecording(String location) async {
  try {
    final response = await web.window.fetch(location.toJS).toDart;
    final buffer = await response.arrayBuffer().toDart;
    return buffer.toDart.asUint8List();
  } finally {
    try {
      web.URL.revokeObjectURL(location);
    } catch (_) {}
  }
}

Future<void> discardRecording(String location) async {
  if (location.startsWith('blob:')) web.URL.revokeObjectURL(location);
}
