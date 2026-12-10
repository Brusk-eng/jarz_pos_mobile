import 'dart:typed_data';

/// One Studio file read through `share.file`: the bytes, the file name the
/// server gave it and its type. What the share sheet and the "Save" button of
/// the web app hand to the device.
class StudioFile {
  const StudioFile({
    required this.bytes,
    required this.name,
    required this.mime,
  });

  final Uint8List bytes;
  final String name;
  final String mime;
}

final _dispositionName = RegExp(
  r'''filename\*?=(?:UTF-8'')?"?([^";]+)"?''',
  caseSensitive: false,
);

/// The file name in a `Content-Disposition` header, or [fallback].
String fileNameFromDisposition(String? header, String fallback) {
  final m = header == null ? null : _dispositionName.firstMatch(header);
  final name = m?.group(1)?.trim();
  return name == null || name.isEmpty ? fallback : Uri.decodeComponent(name);
}
