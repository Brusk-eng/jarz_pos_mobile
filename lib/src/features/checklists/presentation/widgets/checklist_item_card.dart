import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../models/checklist_models.dart';
import '../checklist_labels.dart';

/// One checkpoint as a big, tappable card: built for a glance and a thumb.
///
/// Pending: an empty circle, the title, when it is due and how often.
/// Overdue: the same, in red, with "Late". Done: a green tick, who and when.
class ChecklistItemCard extends StatelessWidget {
  final ChecklistItem item;
  final DateTime now;
  final bool busy;
  final bool showLocation;
  final VoidCallback? onTap;

  const ChecklistItemCard({
    super.key,
    required this.item,
    required this.now,
    this.busy = false,
    this.showLocation = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final overdue = item.isPending && item.overdue;

    final Color accent;
    final IconData icon;
    if (item.isDone) {
      accent = item.outOfRange ? checklistOrange : checklistGreen;
      icon = item.outOfRange ? Icons.warning_rounded : Icons.check_circle;
    } else if (item.isMissed) {
      accent = checklistRed;
      icon = Icons.cancel;
    } else if (overdue) {
      accent = checklistRed;
      icon = Icons.schedule;
    } else {
      accent = scheme.outline;
      icon = Icons.radio_button_unchecked;
    }

    final chips = <Widget>[
      if (item.isPending && item.dueAt != null)
        _Chip(
          icon: Icons.access_time,
          text: checklistDueText(l10n, item.dueAt!, now),
          color: overdue ? checklistRed : null,
        ),
      _Chip(text: checklistFrequencyLabel(l10n, item.frequency)),
      if (overdue)
        _Chip(text: l10n.checklistOverdue, color: checklistRed, filled: true),
      if (item.isMissed)
        _Chip(text: l10n.checklistMissed, color: checklistRed, filled: true),
      if (item.isDone && item.late)
        _Chip(text: l10n.checklistDoneLate, color: checklistOrange),
      if (showLocation && item.locationDisplay.isNotEmpty)
        _Chip(icon: Icons.store_outlined, text: item.locationDisplay),
    ];

    final doneLine = item.isDone
        ? [
            if (item.doneByDisplay.isNotEmpty) item.doneByDisplay,
            if (item.doneAt != null) checklistStampText(l10n, item.doneAt!, now),
          ].join(' · ')
        : '';

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 5),
      elevation: 0,
      color: item.isDone
          ? checklistGreen.withValues(alpha: 0.07)
          : (overdue || item.isMissed)
          ? checklistRed.withValues(alpha: 0.06)
          : scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: (overdue || item.isMissed)
              ? checklistRed.withValues(alpha: 0.5)
              : scheme.outlineVariant,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: busy ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 44,
                  height: 44,
                  child: busy
                      ? const Padding(
                          padding: EdgeInsets.all(10),
                          child: CircularProgressIndicator(strokeWidth: 3),
                        )
                      : Icon(icon, size: 40, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          decoration: item.isDone
                              ? TextDecoration.lineThrough
                              : null,
                          decorationColor: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 4, children: chips),
                      if (item.isDone &&
                          (doneLine.isNotEmpty || item.value != null)) ...[
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            if (item.value != null) ...[
                              Text(
                                checklistValueText(item),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                  color: item.outOfRange
                                      ? checklistRed
                                      : checklistGreen,
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                doneLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (item.isPending) ...[
                  const SizedBox(width: 8),
                  if (item.isReading)
                    Icon(Icons.thermostat, size: 28, color: scheme.primary),
                  if (item.photoRequired)
                    Icon(Icons.photo_camera, size: 28, color: scheme.primary),
                ] else if (item.hasPhoto)
                  Icon(Icons.photo_outlined, color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final IconData? icon;
  final String text;
  final Color? color;
  final bool filled;

  const _Chip({this.icon, required this.text, this.color, this.filled = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = filled ? Colors.white : (color ?? scheme.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: filled
            ? (color ?? scheme.primary)
            : (color ?? scheme.onSurfaceVariant).withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 13,
                fontWeight: filled ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
