import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// The browser clipboard; Safari on an iPhone can refuse the write unless it
/// happens inside the tap, so a refusal falls back to the copy command on a
/// hidden text box, which Safari allows for a moment after the tap.
Future<bool> writeClipboardText(String text) async {
  try {
    await web.window.navigator.clipboard.writeText(text).toDart;
    return true;
  } catch (_) {
    return _copyWithCommand(text);
  }
}

bool _copyWithCommand(String text) {
  final area = web.document.createElement('textarea') as web.HTMLTextAreaElement
    ..value = text
    ..readOnly = true;
  area.style
    ..position = 'fixed'
    ..top = '0'
    ..left = '-9999px'
    ..opacity = '0'
    ..setProperty('font-size', '16px');
  web.document.body!.append(area);
  try {
    area.select();
    area.setSelectionRange(0, text.length);
    return web.document.execCommand('copy');
  } catch (_) {
    return false;
  } finally {
    area.remove();
  }
}
