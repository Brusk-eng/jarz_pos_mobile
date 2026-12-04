import 'dart:typed_data' show Uint8List;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../../../core/theme/studio_tokens.dart';
import '../assistant_strings.dart';

String assistantClock(int seconds) {
  final m = seconds ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// The bottom bar, pure UI (no notifier): photo tray, mode pill, then one row
/// `[camera] [gallery] [field] [mic <-> send]`. While recording an inline
/// strip replaces the row. Same layout and keys as the POS assistant's bar.
class AssistantComposerBar extends StatelessWidget {
  const AssistantComposerBar({
    super.key,
    required this.controller,
    required this.photos,
    required this.maxPhotos,
    required this.canType,
    required this.recording,
    required this.recordingSeconds,
    required this.maxSeconds,
    required this.modeLabel,
    required this.modeIcon,
    required this.onModeTap,
    required this.onSend,
    required this.onMic,
    required this.onCancelRecording,
    required this.onCamera,
    required this.onGallery,
    required this.onRemovePhoto,
  });

  final TextEditingController controller;
  final List<Uint8List> photos;
  final int maxPhotos;
  final bool canType;
  final bool recording;
  final int recordingSeconds;
  final int maxSeconds;
  final String modeLabel;
  final IconData modeIcon;
  final VoidCallback onModeTap;
  final VoidCallback onSend;
  final VoidCallback onMic;
  final VoidCallback onCancelRecording;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final void Function(int index) onRemovePhoto;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    final full = photos.length >= maxPhotos;
    return Material(
      elevation: 3,
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (photos.isNotEmpty)
              SizedBox(
                key: const ValueKey('assistant-tray'),
                height: 68,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: photos.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => _Thumb(
                    key: ValueKey('tray-photo-$i'),
                    bytes: photos[i],
                    onRemove: recording ? null : () => onRemovePhoto(i),
                    tooltip: s.studioAssistantRemovePhoto,
                  ),
                ),
              ),
            if (!recording)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: 4,
                    bottom: 2,
                  ),
                  child: ActionChip(
                    key: const ValueKey('assistant-mode-pill'),
                    visualDensity: VisualDensity.compact,
                    tooltip: s.studioAssistantModeTooltip,
                    avatar: Icon(modeIcon, size: 16),
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            modeLabel,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const Icon(Icons.expand_more, size: 16),
                      ],
                    ),
                    onPressed: onModeTap,
                  ),
                ),
              ),
            if (recording)
              _RecordingStrip(
                seconds: recordingSeconds,
                maxSeconds: maxSeconds,
                onCancel: onCancelRecording,
                onStop: onMic,
              )
            else
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (context, value, _) {
                  final hasText = value.text.trim().isNotEmpty;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (!kIsWeb)
                        _SmallIcon(
                          tooltip: s.studioAssistantCamera,
                          icon: Icons.photo_camera_outlined,
                          onPressed: canType && !full ? onCamera : null,
                        ),
                      _SmallIcon(
                        tooltip: s.studioAssistantGallery,
                        icon: Icons.photo_library_outlined,
                        onPressed: canType && !full ? onGallery : null,
                      ),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('assistant-field'),
                          controller: controller,
                          enabled: canType,
                          minLines: 1,
                          maxLines: 6,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          decoration: InputDecoration(
                            isDense: true,
                            filled: true,
                            fillColor: scheme.surfaceContainerHighest,
                            hintText: s.studioAssistantComposerHint,
                            hintMaxLines: 1,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(22),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      if (hasText)
                        IconButton.filled(
                          key: const ValueKey('assistant-send'),
                          tooltip: s.studioAssistantSend,
                          icon: const Icon(Icons.send),
                          onPressed: canType ? onSend : null,
                        )
                      else ...[
                        IconButton.filled(
                          key: const ValueKey('assistant-mic'),
                          tooltip: s.studioAssistantMic,
                          icon: const Icon(Icons.mic),
                          onPressed: canType ? onMic : null,
                        ),
                        if (photos.isNotEmpty)
                          IconButton.filledTonal(
                            key: const ValueKey('assistant-send'),
                            tooltip: s.studioAssistantSend,
                            icon: const Icon(Icons.send),
                            onPressed: canType ? onSend : null,
                          ),
                      ],
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _SmallIcon extends StatelessWidget {
  const _SmallIcon({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon),
    visualDensity: VisualDensity.compact,
    constraints: const BoxConstraints.tightFor(width: 40, height: 44),
    padding: EdgeInsets.zero,
    onPressed: onPressed,
  );
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    super.key,
    required this.bytes,
    required this.onRemove,
    required this.tooltip,
  });
  final Uint8List bytes;
  final VoidCallback? onRemove;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 64,
      height: 64,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    ColoredBox(color: scheme.surfaceContainerHighest),
              ),
            ),
          ),
          PositionedDirectional(
            top: -6,
            end: -6,
            child: Semantics(
              button: true,
              label: tooltip,
              child: InkWell(
                key: const ValueKey('tray-remove'),
                customBorder: const CircleBorder(),
                onTap: onRemove,
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: scheme.inverseSurface,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.close,
                    size: 14,
                    color: scheme.onInverseSurface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordingStrip extends StatelessWidget {
  const _RecordingStrip({
    required this.seconds,
    required this.maxSeconds,
    required this.onCancel,
    required this.onStop,
  });
  final int seconds;
  final int maxSeconds;
  final VoidCallback onCancel;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final theme = Theme.of(context);
    const red = StudioColors.danger;
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: red,
      fontWeight: FontWeight.w600,
    );
    return Container(
      key: const ValueKey('assistant-recording-strip'),
      padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 6, 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: s.studioAssistantRecordingCancel,
            icon: const Icon(Icons.delete_outline),
            onPressed: onCancel,
          ),
          const Icon(Icons.fiber_manual_record, size: 14, color: red),
          const SizedBox(width: 6),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    s.studioAssistantRecordingLabel,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
                const SizedBox(width: 8),
                // Always "0:17 / 2:00", also right to left.
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '${assistantClock(seconds)} / ${assistantClock(maxSeconds)}',
                    key: const ValueKey('recording-clock'),
                    style: style,
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: s.studioAssistantRecordingStop,
            child: IconButton.filled(
              key: const ValueKey('assistant-mic'),
              tooltip: s.studioAssistantRecordingSend,
              style: IconButton.styleFrom(backgroundColor: red),
              icon: const Icon(Icons.stop_rounded),
              onPressed: onStop,
            ),
          ),
        ],
      ),
    );
  }
}
