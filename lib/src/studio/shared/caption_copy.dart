import 'package:flutter/material.dart';
import '../core/theme/studio_theme.dart';
import 'bidi_text.dart';
import 'studio_clipboard.dart';
import 'studio_toast.dart';
import 'studio_tr.dart';

/// The caption as it goes on the clipboard: exactly as stored (Arabic, the
/// blank line, English, the hashtag line; line breaks kept), only without the
/// invisible bidi marks the server may wrap around a phrase. Null when there is
/// nothing to copy.
String? captionForCopy(String? caption) {
  final text = caption;
  if (text == null || text.trim().isEmpty) return null;
  return withoutBidiIsolates(text);
}

/// Puts [caption] on the clipboard and says so. True when something was copied.
///
/// Call it straight from a tap: Safari on an iPhone only writes the clipboard
/// from a tap.
Future<bool> copyStudioCaption(BuildContext context, String? caption) async {
  final text = captionForCopy(caption);
  final copied = context.tr('Caption copied.', 'الكابشن اتنسخ.');
  final nothing = context.tr(
    'There is no caption to copy.',
    'مفيش كابشن ينفع يتنسخ.',
  );
  final failed = context.tr(
    'Could not copy. Select the text and copy it.',
    'ماقدرتش أنسخ. حدد النص وانسخه.',
  );
  if (text == null) {
    showStudioToast(nothing);
    return false;
  }
  if (!await writeClipboardText(text)) {
    showStudioToast(failed);
    return false;
  }
  showStudioToast(copied);
  return true;
}

/// "Copy caption": one tap copies the whole caption. Shown next to every
/// caption that is read-only on screen.
class CaptionCopyButton extends StatelessWidget {
  const CaptionCopyButton({
    super.key,
    required this.caption,
    this.iconOnly = false,
  });

  /// The whole caption as stored. Null or blank hides the button.
  final String? caption;

  /// Only the icon (with a tooltip), for a tight title row.
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    if (captionForCopy(caption) == null) return const SizedBox.shrink();
    if (iconOnly) {
      return IconButton(
        key: const ValueKey('caption-copy'),
        tooltip: context.tr('Copy caption', 'انسخ الكابشن'),
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.copy, size: 18),
        onPressed: () => copyStudioCaption(context, caption),
      );
    }
    return TextButton.icon(
      key: const ValueKey('caption-copy'),
      icon: const Icon(Icons.copy, size: 18),
      label: Text(context.tr('Copy caption', 'انسخ الكابشن')),
      onPressed: () => copyStudioCaption(context, caption),
    );
  }
}

bool _hasArabic(String s) => RegExp(r'[؀-ۿ]').hasMatch(s);

/// A read-only caption with its title and a Copy button: each line in its own
/// direction (an Arabic line right to left, the hashtag line left to right).
class CaptionBlock extends StatelessWidget {
  const CaptionBlock({super.key, required this.caption});

  final String? caption;

  @override
  Widget build(BuildContext context) {
    final text = captionForCopy(caption);
    if (text == null) return const SizedBox.shrink();
    final lines = text.split('\n');
    return Column(
      key: const ValueKey('caption-block'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr('Caption', 'الكابشن'),
                style: StudioTextStyles.sectionLabel,
              ),
            ),
            CaptionCopyButton(caption: caption),
          ],
        ),
        for (final (i, line) in lines.indexed)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              line.isEmpty ? ' ' : line,
              key: ValueKey('caption-line-$i'),
              textDirection: _hasArabic(line)
                  ? TextDirection.rtl
                  : TextDirection.ltr,
            ),
          ),
      ],
    );
  }
}
