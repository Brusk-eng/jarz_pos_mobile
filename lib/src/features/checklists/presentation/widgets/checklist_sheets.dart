import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../models/checklist_models.dart';
import '../../state/checklist_providers.dart';
import '../checklist_labels.dart';
import 'checklist_photo.dart';

/// The "do it" sheet for one pending checkpoint: what to do, the camera if a
/// photo is needed, the number if it is a reading, and ONE big "Done" button.
/// Answers true when the item was ticked.
Future<bool> showChecklistCompleteSheet(
  BuildContext context,
  ChecklistItem item,
) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _CompleteSheet(item: item),
  );
  return done ?? false;
}

class _CompleteSheet extends ConsumerStatefulWidget {
  final ChecklistItem item;
  const _CompleteSheet({required this.item});

  @override
  ConsumerState<_CompleteSheet> createState() => _CompleteSheetState();
}

class _CompleteSheetState extends ConsumerState<_CompleteSheet> {
  final _reading = TextEditingController();
  final _note = TextEditingController();
  ChecklistPhoto? _photo;
  bool _saving = false;
  String? _error;

  ChecklistItem get item => widget.item;

  @override
  void dispose() {
    _reading.dispose();
    _note.dispose();
    super.dispose();
  }

  double? get _value => checklistParseReading(_reading.text);

  bool get _ready =>
      !_saving &&
      (!item.photoRequired || _photo != null) &&
      (!item.isReading || _value != null);

  Future<void> _takePhoto() async {
    final photo = await pickChecklistPhoto(context);
    if (photo == null || !mounted) return;
    setState(() => _photo = photo);
  }

  Future<bool> _confirmOutOfRange(double value) async {
    final l10n = context.l10n;
    final range =
        checklistRangeText(
          l10n,
          min: item.readingMin,
          max: item.readingMax,
          unit: item.readingUnit,
        ) ??
        '';
    final valueText =
        '${checklistFormatNumber(value)}${item.readingUnit.isEmpty ? '' : ' ${item.readingUnit}'}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.warning_rounded, color: checklistOrange, size: 40),
        title: Text(l10n.checklistOutOfRangeTitle),
        content: Text(
          l10n.checklistOutOfRangeConfirm(valueText, range),
          style: const TextStyle(fontSize: 17),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.checklistFixReading),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: checklistOrange),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.checklistSaveAnyway),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _submit() async {
    if (!_ready) return;
    final value = item.isReading ? _value : null;
    if (value != null && item.readingOutOfRange(value)) {
      if (!await _confirmOutOfRange(value)) return;
      if (!mounted) return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(myChecklistProvider.notifier)
          .complete(item, value: value, note: _note.text, photo: _photo);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = checklistErrorMessage(context, e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final value = _value;
    final outOfRange =
        item.isReading && value != null && item.readingOutOfRange(value);
    final range = checklistRangeText(
      l10n,
      min: item.readingMin,
      max: item.readingMax,
      unit: item.readingUnit,
    );

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              item.title,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            if (item.dueAt != null) ...[
              const SizedBox(height: 4),
              Text(
                checklistDueText(l10n, item.dueAt!, DateTime.now()),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: item.overdue ? checklistRed : scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (item.instructions.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  item.instructions,
                  style: theme.textTheme.bodyLarge?.copyWith(fontSize: 17),
                ),
              ),
            ],
            if (item.photoRequired) ...[
              const SizedBox(height: 16),
              if (_photo == null)
                SizedBox(
                  height: 76,
                  child: OutlinedButton.icon(
                    key: const ValueKey('checklist-take-photo'),
                    onPressed: _saving ? null : _takePhoto,
                    icon: const Icon(Icons.photo_camera, size: 32),
                    label: Text(
                      l10n.checklistTakePhoto,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: BorderSide(color: scheme.primary, width: 2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                )
              else
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: GestureDetector(
                        onTap: () =>
                            showChecklistPhotoDialog(context, _photo!.bytes),
                        child: Image.memory(
                          _photo!.bytes,
                          width: 120,
                          height: 120,
                          fit: BoxFit.cover,
                          cacheWidth: 240,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: _saving ? null : _takePhoto,
                        icon: const Icon(Icons.replay),
                        label: Text(
                          l10n.checklistRetakePhoto,
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                    ),
                  ],
                ),
            ],
            if (item.isReading) ...[
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey('checklist-reading'),
                controller: _reading,
                enabled: !_saving,
                autofocus: !item.photoRequired,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
                decoration: InputDecoration(
                  labelText: l10n.checklistReadingLabel,
                  suffixText: item.readingUnit.isEmpty ? null : item.readingUnit,
                  suffixStyle: const TextStyle(fontSize: 22),
                  helperText: range == null
                      ? null
                      : l10n.checklistAllowedRange(range),
                  helperStyle: const TextStyle(fontSize: 15),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (outOfRange) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.warning_rounded, color: checklistOrange),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        l10n.checklistOutOfRangeWarning,
                        style: const TextStyle(
                          color: checklistOrange,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _note,
              enabled: !_saving,
              maxLines: 2,
              minLines: 1,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                hintText: l10n.checklistNoteHint,
                prefixIcon: const Icon(Icons.edit_note),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(
                  color: checklistRed,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              height: 68,
              child: FilledButton.icon(
                key: const ValueKey('checklist-done'),
                onPressed: _ready ? _submit : null,
                style: FilledButton.styleFrom(
                  backgroundColor: checklistGreen,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                icon: _saving
                    ? const SizedBox(
                        width: 26,
                        height: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check, size: 34),
                label: Text(
                  l10n.checklistDoneButton,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Everything about one checkpoint, read-only, with its photo. [onUndo]
/// (when given) adds an Undo button behind a confirmation.
Future<void> showChecklistItemDetailSheet(
  BuildContext context,
  ChecklistItem item, {
  Future<void> Function()? onUndo,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _DetailSheet(item: item, onUndo: onUndo),
  );
}

class _DetailSheet extends StatefulWidget {
  final ChecklistItem item;
  final Future<void> Function()? onUndo;
  const _DetailSheet({required this.item, this.onUndo});

  @override
  State<_DetailSheet> createState() => _DetailSheetState();
}

class _DetailSheetState extends State<_DetailSheet> {
  bool _busy = false;
  String? _error;

  ChecklistItem get item => widget.item;

  Future<void> _undo() async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.checklistUndoConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.checklistUndo),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onUndo!();
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = checklistErrorMessage(context, e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final range = checklistRangeText(
      l10n,
      min: item.readingMin,
      max: item.readingMax,
      unit: item.readingUnit,
    );

    final (statusText, statusColor) = item.isDone
        ? (l10n.checklistStatusDone, checklistGreen)
        : item.isMissed
        ? (l10n.checklistMissed, checklistRed)
        : item.overdue
        ? (l10n.checklistOverdue, checklistRed)
        : (l10n.checklistStatusPending, scheme.onSurfaceVariant);

    Widget row(IconData icon, String text, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color ?? scheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyLarge?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            item.title,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                item.isDone && item.late
                    ? '$statusText · ${l10n.checklistDoneLate}'
                    : statusText,
                style: TextStyle(
                  color: statusColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (item.locationDisplay.isNotEmpty)
            row(Icons.store_outlined, item.locationDisplay),
          row(Icons.repeat, checklistFrequencyLabel(l10n, item.frequency)),
          if (item.dueAt != null)
            row(Icons.access_time, checklistDueText(l10n, item.dueAt!, now)),
          if (item.instructions.isNotEmpty)
            row(Icons.info_outline, item.instructions),
          if (item.isDone)
            row(
              Icons.check_circle,
              [
                if (item.doneByDisplay.isNotEmpty) item.doneByDisplay,
                if (item.doneAt != null)
                  checklistStampText(l10n, item.doneAt!, now),
              ].join(' · '),
              color: checklistGreen,
            ),
          if (item.value != null)
            row(
              item.outOfRange ? Icons.warning_rounded : Icons.thermostat,
              [
                checklistValueText(item),
                if (range != null) l10n.checklistAllowedRange(range),
              ].join('  ·  '),
              color: item.outOfRange ? checklistRed : null,
            ),
          if (item.note.isNotEmpty) row(Icons.edit_note, item.note),
          if (item.hasPhoto) ...[
            const SizedBox(height: 10),
            ChecklistPhotoView(itemName: item.name, height: 260),
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: checklistRed)),
          ],
          if (widget.onUndo != null) ...[
            const SizedBox(height: 16),
            SizedBox(
              height: 56,
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _undo,
                icon: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.undo),
                label: Text(
                  l10n.checklistUndo,
                  style: const TextStyle(fontSize: 18),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
