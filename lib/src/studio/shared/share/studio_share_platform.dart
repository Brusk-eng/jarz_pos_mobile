import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/studio_file.dart';
import 'studio_share_platform_io.dart'
    if (dart.library.js_interop) 'studio_share_platform_web.dart'
    as impl;

/// What happened when files were handed to the device.
enum StudioShareResult {
  /// The share sheet took them.
  shared,

  /// The person closed the share sheet.
  cancelled,

  /// The browser wants a fresh tap (Safari lets a share run only inside the
  /// tap that asked for it, and the files took too long to arrive).
  needsTap,

  /// This device or browser cannot share these files.
  unsupported,

  /// Something else went wrong.
  failed,
}

/// The device side of Share and Save, behind one interface so tests replace it.
/// Web: the Web Share API level 2 (`navigator.share({files})`) and a real file
/// download. Android and iOS apps: `share_plus`.
abstract class StudioSharePlatform {
  /// True in the browser (the PWA on an iPhone included).
  bool get isWeb;

  /// Whether the share sheet takes files of this kind here. Checked before
  /// anything is fetched, so it must be a synchronous call.
  bool supportsFileShare({required bool video});

  /// Copies [caption] (when not empty) and opens the share sheet with [files],
  /// both started inside the tap, the caption first.
  Future<StudioShareResult> share(List<StudioFile> files, {String? caption});

  /// Starts a real file download of [file]. False when this platform has no
  /// such thing (the app then opens the signed link, as before).
  Future<bool> saveFile(StudioFile file);

  /// Puts [text] on the clipboard.
  Future<void> copyText(String text);
}

final studioSharePlatformProvider = Provider<StudioSharePlatform>(
  (ref) => impl.createSharePlatform(),
);
