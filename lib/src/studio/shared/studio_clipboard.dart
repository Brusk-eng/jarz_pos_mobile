import 'studio_clipboard_io.dart'
    if (dart.library.js_interop) 'studio_clipboard_web.dart'
    as impl;

/// Puts [text] on the clipboard. True when it was copied.
///
/// On the web it uses the browser's clipboard and, when Safari refuses that
/// (it only allows the write inside a tap), the older copy command. Call it
/// straight from a tap handler. In the Android app it is the system clipboard.
Future<bool> writeClipboardText(String text) => impl.writeClipboardText(text);
