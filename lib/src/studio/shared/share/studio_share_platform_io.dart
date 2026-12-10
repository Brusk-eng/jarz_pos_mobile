import 'dart:io';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/studio_file.dart';
import 'studio_share_platform.dart';

StudioSharePlatform createSharePlatform() => _IoSharePlatform();

/// Android and iOS apps: the system share sheet through `share_plus`. The
/// files are written to the temp folder first, under the name the server gave.
class _IoSharePlatform implements StudioSharePlatform {
  @override
  bool get isWeb => false;

  @override
  bool supportsFileShare({required bool video}) => true;

  @override
  Future<void> copyText(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  @override
  Future<bool> saveFile(StudioFile file) async => false;

  @override
  Future<StudioShareResult> share(
    List<StudioFile> files, {
    String? caption,
  }) async {
    try {
      if (caption != null && caption.trim().isNotEmpty) await copyText(caption);
      final dir = await Directory.systemTemp.createTemp('studio-share-');
      final shared = <XFile>[];
      for (final f in files) {
        final out = File('${dir.path}${Platform.pathSeparator}${f.name}');
        await out.writeAsBytes(f.bytes, flush: true);
        shared.add(XFile(out.path, mimeType: f.mime, name: f.name));
      }
      final result = await SharePlus.instance.share(ShareParams(files: shared));
      return result.status == ShareResultStatus.dismissed
          ? StudioShareResult.cancelled
          : StudioShareResult.shared;
    } catch (_) {
      return StudioShareResult.failed;
    }
  }
}
