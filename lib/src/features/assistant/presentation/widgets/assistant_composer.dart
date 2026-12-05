import 'dart:typed_data' show Uint8List;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../state/assistant_notifier.dart';
import 'assistant_kind_ui.dart';

String assistantClock(int seconds) {
  final m = seconds ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// The bottom bar: photo tray, mode pill, then one row
/// `[camera] [gallery] [field] [mic] [send when there is text or a photo]`.
/// While recording, an inline
/// strip replaces the row.
class AssistantComposer extends StatelessWidget {
  const AssistantComposer({
    super.key,
    required this.state,
    required this.controller,
    required this.modeLabel,
    required this.onModeTap,
    required this.onSend,
    required this.onMic,
    required this.onCancelRecording,
    required this.onCamera,
    required this.onGallery,
    required this.onRemovePhoto,
  });

  final AssistantState state;
  final TextEditingController controller;

  /// The label of the current mode (kind label or "Auto").
  final String modeLabel;
  final VoidCallback onModeTap;
  final VoidCallback onSend;
  final VoidCallback onMic;
  final VoidCallback onCancelRecording;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final void Function(int index) onRemovePhoto;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final recording = state.phase == AssistantPhase.recording;
    final canType = state.acceptsInput;
    final photos = state.attachments;
    final full = photos.length >= kAssistantMaxPhotos;
    final mode = state.selectedKind;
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
                    bytes: photos[i].bytes,
                    onRemove: recording ? null : () => onRemovePhoto(i),
                    tooltip: l10n.assistantRemovePhoto,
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
                    tooltip: l10n.assistantModeTooltip,
                    avatar: Icon(
                      mode == null
                          ? Icons.auto_awesome
                          : assistantKindIcon(mode),
                      size: 16,
                    ),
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
                seconds: state.recordingSeconds,
                maxSeconds: state.maxAudioSeconds,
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
                          tooltip: l10n.assistantCamera,
                          icon: Icons.photo_camera_outlined,
                          onPressed: canType && !full ? onCamera : null,
                        ),
                      _SmallIcon(
                        tooltip: l10n.assistantGallery,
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
                            hintText: l10n.assistantComposerHint,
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
                      // The mic stays on screen even with text typed: a voice
                      // note is sent together with the typed text, so hiding
                      // it left no way to speak once anything was written.
                      if (hasText)
                        IconButton.filledTonal(
                          key: const ValueKey('assistant-mic'),
                          tooltip: l10n.assistantRecordStart,
                          icon: const Icon(Icons.mic),
                          onPressed: canType ? onMic : null,
                        )
                      else
                        IconButton.filled(
                          key: const ValueKey('assistant-mic'),
                          tooltip: l10n.assistantRecordStart,
                          icon: const Icon(Icons.mic),
                          onPressed: canType ? onMic : null,
                        ),
                      if (hasText)
                        IconButton.filled(
                          key: const ValueKey('assistant-send'),
                          tooltip: l10n.assistantSend,
                          // Flips with the reading direction.
                          icon: const Icon(Icons.send),
                          onPressed: canType ? onSend : null,
                        )
                      else if (photos.isNotEmpty)
                        IconButton.filledTonal(
                          key: const ValueKey('assistant-send'),
                          tooltip: l10n.assistantSend,
                          icon: const Icon(Icons.send),
                          onPressed: canType ? onSend : null,
                        ),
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
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final red = Colors.red.shade600;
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
            tooltip: l10n.assistantRecordCancel,
            icon: const Icon(Icons.delete_outline),
            onPressed: onCancel,
          ),
          Icon(Icons.fiber_manual_record, size: 14, color: red),
          const SizedBox(width: 6),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    l10n.assistantRecordingLabel,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Always "0:17 / 2:00", also in right-to-left.
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '${assistantClock(seconds)} / ${assistantClock(maxSeconds)}',
                    key: const ValueKey('recording-clock'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: l10n.assistantRecordStop,
            child: IconButton.filled(
              key: const ValueKey('assistant-mic'),
              tooltip: l10n.assistantRecordingSend,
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
