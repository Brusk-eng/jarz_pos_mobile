import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../data/studio_file.dart';
import 'studio_share_platform.dart';

StudioSharePlatform createSharePlatform() => _WebSharePlatform();

/// The browser, including Safari on an iPhone and the home-screen PWA.
///
/// Safari lets `navigator.share` run only inside the tap that asked for it, so
/// [share] starts the clipboard write and the share call in the same turn,
/// with nothing awaited between them. The widget fetches the files before
/// calling it whenever it can.
class _WebSharePlatform implements StudioSharePlatform {
  @override
  bool get isWeb => true;

  web.File _file(StudioFile f) => web.File(
    <JSAny>[f.bytes.toJS].toJS,
    f.name,
    web.FilePropertyBag(type: f.mime),
  );

  web.ShareData _data(List<web.File> files) => web.ShareData(files: files.toJS);

  @override
  bool supportsFileShare({required bool video}) {
    try {
      final nav = web.window.navigator;
      if (!nav.hasProperty('share'.toJS).toDart ||
          !nav.hasProperty('canShare'.toJS).toDart) {
        return false;
      }
      final probe = <web.File>[
        web.File(
          <JSAny>[].toJS,
          'a.jpg',
          web.FilePropertyBag(type: 'image/jpeg'),
        ),
        if (video)
          web.File(
            <JSAny>[].toJS,
            'a.mp4',
            web.FilePropertyBag(type: 'video/mp4'),
          ),
      ];
      return nav.canShare(_data(probe));
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> copyText(String text) async {
    try {
      await web.window.navigator.clipboard.writeText(text).toDart;
    } catch (_) {
      // A blocked clipboard must not stop the share.
    }
  }

  @override
  Future<StudioShareResult> share(
    List<StudioFile> files, {
    String? caption,
  }) async {
    final nav = web.window.navigator;
    final data = _data([for (final f in files) _file(f)]);
    try {
      if (!nav.canShare(data)) return StudioShareResult.unsupported;
    } catch (_) {
      return StudioShareResult.unsupported;
    }
    // Both calls start here, in the tap; nothing is awaited before the share.
    Future<void>? copied;
    if (caption != null && caption.trim().isNotEmpty) {
      copied = copyText(caption);
    }
    try {
      final done = nav.share(data).toDart;
      if (copied != null) await copied;
      await done;
      return StudioShareResult.shared;
    } catch (e) {
      final text = '$e';
      if (text.contains('AbortError')) return StudioShareResult.cancelled;
      if (text.contains('NotAllowedError')) return StudioShareResult.needsTap;
      return StudioShareResult.failed;
    }
  }

  @override
  Future<bool> saveFile(StudioFile file) async {
    try {
      final blob = web.Blob(
        <JSAny>[file.bytes.toJS].toJS,
        web.BlobPropertyBag(type: file.mime),
      );
      final url = web.URL.createObjectURL(blob);
      final a = web.document.createElement('a') as web.HTMLAnchorElement
        ..href = url
        ..download = file.name
        ..style.display = 'none';
      web.document.body!.append(a);
      a.click();
      a.remove();
      // Give the browser a moment to start the download before the URL goes.
      Timer(const Duration(seconds: 60), () => web.URL.revokeObjectURL(url));
      return true;
    } catch (_) {
      return false;
    }
  }
}
