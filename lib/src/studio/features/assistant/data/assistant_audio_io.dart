import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

Future<String> newRecordingPath() async {
  final temp = await getTemporaryDirectory();
  final dir = Directory(
    '${temp.path}${Platform.pathSeparator}studio_assistant_voice',
  );
  await dir.create(recursive: true);
  return '${dir.path}${Platform.pathSeparator}'
      'note_${DateTime.now().microsecondsSinceEpoch}.m4a';
}

Future<Uint8List> readRecording(String location) async {
  final file = File(location);
  try {
    return await file.readAsBytes();
  } finally {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

Future<void> discardRecording(String location) async {
  if (location.isEmpty) return;
  final file = File(location);
  if (await file.exists()) await file.delete();
}
