import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/staff_api.dart';
import '../../core/l10n/staff_strings.dart';
import '../requests/staff_error_text.dart';
import '../tasks/staff_json.dart';

const _checklistApi = 'jarz_pos.api.checklists';

/// Picks a photo and returns (base64, filename), or null. Overridable in tests.
typedef StaffPhotoPicker = Future<({String data, String filename})?> Function(
    ImageSource source);

Future<({String data, String filename})?> _defaultPhotoPicker(
    ImageSource source) async {
  final f = await ImagePicker()
      .pickImage(source: source, maxWidth: 1600, imageQuality: 80);
  if (f == null) return null;
  return (data: base64Encode(await f.readAsBytes()), filename: f.name);
}

final staffPhotoPickerProvider =
    Provider<StaffPhotoPicker>((ref) => _defaultPhotoPicker);

/// Today's checklist for my location + the items assigned to me personally.
/// Selecting a location is passed through when a person works several.
final staffChecklistProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String?>((ref, location) async {
  final api = ref.watch(staffApiProvider);
  return api.post('$_checklistApi.get_my_checklist',
      {if (location != null && location.isNotEmpty) 'location': location});
});

class StaffChecklistsScreen extends ConsumerStatefulWidget {
  const StaffChecklistsScreen({super.key});

  @override
  ConsumerState<StaffChecklistsScreen> createState() =>
      _StaffChecklistsScreenState();
}

class _StaffChecklistsScreenState extends ConsumerState<StaffChecklistsScreen> {
  String? _location;
  bool _busy = false;

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  void _refresh() => ref.invalidate(staffChecklistProvider(_location));

  Future<void> _undo(Map<String, dynamic> item) async {
    setState(() => _busy = true);
    try {
      final res = await ref
          .read(staffApiProvider)
          .post('$_checklistApi.undo_item', {'name': str(item['name'])});
      if (res['ok'] == false && mounted) _toast(staffErrorText(context, res));
      _refresh();
    } catch (e) {
      if (mounted) _toast(staffErrorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _complete(Map<String, dynamic> item) async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CompleteSheet(item: item),
    );
    if (result == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final res = await ref.read(staffApiProvider).post(
          '$_checklistApi.complete_item',
          {'name': str(item['name']), ...result});
      if (res['ok'] == false && mounted) _toast(staffErrorText(context, res));
      _refresh();
    } catch (e) {
      if (mounted) _toast(staffErrorText(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(staffChecklistProvider(_location));
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'Checklists', 'قوايم المتابعة'))),
      body: RefreshIndicator(
        onRefresh: () async {
          _refresh();
          await ref
              .read(staffChecklistProvider(_location).future)
              .catchError((_) => <String, dynamic>{});
        },
        child: async.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                Text(staffErrorText(context, e), textAlign: TextAlign.center),
                TextButton(
                    onPressed: _refresh,
                    child: Text(tr(context, 'Retry', 'حاول تاني'))),
              ]),
            ),
          ]),
          data: (data) {
            final locations = asMapList(data['locations']);
            final items = [
              ...asMapList(data['items']),
              ...asMapList(data['person_items']),
            ];
            final counts = asMap(data['counts']);
            final total = numOf(counts['total'])?.toInt() ?? items.length;
            final done = numOf(counts['done'])?.toInt() ?? 0;
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(12),
              children: [
                if (locations.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(spacing: 8, children: [
                      for (final l in locations)
                        ChoiceChip(
                          label: Text(pick(l, ['label', 'location'])),
                          selected: str(l['location']) ==
                              (_location ?? str(data['location'])),
                          onSelected: (_) => setState(
                              () => _location = str(l['location'])),
                        ),
                    ]),
                  ),
                if (total > 0) ...[
                  Text(
                      tr(context, '$done of $total done', 'خلّصت $done من $total')),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: total == 0 ? 0 : done / total),
                  const SizedBox(height: 12),
                ],
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(32),
                    child: Center(
                      child: Text(
                          tr(context, 'No checkpoints for today.',
                              'مفيش قوايم متابعة النهارده.'),
                          textAlign: TextAlign.center),
                    ),
                  ),
                for (final item in items)
                  _ItemTile(
                    item: item,
                    busy: _busy,
                    onComplete: () => _complete(item),
                    onUndo: () => _undo(item),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({
    required this.item,
    required this.busy,
    required this.onComplete,
    required this.onUndo,
  });
  final Map<String, dynamic> item;
  final bool busy;
  final VoidCallback onComplete;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final status = str(item['status']);
    final done = status == 'Done';
    final missed = status == 'Missed';
    final overdue = boolOf(item['overdue']);
    final canComplete = boolOf(item['can_complete']);
    final canUndo = boolOf(item['can_undo']);
    final scheme = Theme.of(context).colorScheme;
    final isReading = str(item['response_type']) == 'Reading';
    final unit = str(item['reading_unit']);
    final details = <String>[
      if (str(item['instructions']).isNotEmpty) str(item['instructions']),
      if (done && isReading && item['value'] != null)
        '${tr(context, 'Reading', 'القراية')}: ${fmtAmount(numOf(item['value']))} $unit',
      if (done && str(item['note']).isNotEmpty) str(item['note']),
      if (str(item['due_at']).length >= 16)
        '${tr(context, 'Due', 'الميعاد')} ${str(item['due_at']).substring(11, 16)}',
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          done
              ? Icons.check_circle
              : missed
                  ? Icons.cancel
                  : Icons.radio_button_unchecked,
          color: done
              ? Colors.green
              : (missed || overdue)
                  ? scheme.error
                  : scheme.outline,
        ),
        title: Text(str(item['title'])),
        subtitle: details.isEmpty ? null : Text(details.join('\n')),
        isThreeLine: details.length > 1,
        trailing: canComplete
            ? FilledButton(
                onPressed: busy ? null : onComplete,
                child: Text(tr(context, 'Done', 'تمام')),
              )
            : (done && canUndo)
                ? TextButton(
                    onPressed: busy ? null : onUndo,
                    child: Text(tr(context, 'Undo', 'تراجع')),
                  )
                : (missed
                    ? Text(tr(context, 'Missed', 'فاتت'),
                        style: TextStyle(color: scheme.error))
                    : null),
      ),
    );
  }
}

class _CompleteSheet extends ConsumerStatefulWidget {
  const _CompleteSheet({required this.item});
  final Map<String, dynamic> item;
  @override
  ConsumerState<_CompleteSheet> createState() => _CompleteSheetState();
}

class _CompleteSheetState extends ConsumerState<_CompleteSheet> {
  final _value = TextEditingController();
  final _note = TextEditingController();
  ({String data, String filename})? _photo;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  bool get _isReading => str(widget.item['response_type']) == 'Reading';
  bool get _photoRequired => boolOf(widget.item['photo_required']);

  Future<void> _pick(ImageSource source) async {
    final p = await ref.read(staffPhotoPickerProvider)(source);
    if (p != null && mounted) setState(() => _photo = p);
  }

  void _submit() {
    num? value;
    if (_isReading) {
      value = num.tryParse(_value.text.trim().replaceAll(',', '.'));
      if (value == null) {
        setState(() => _error =
            tr(context, 'Enter the reading as a number.', 'اكتب القراية كرقم.'));
        return;
      }
    }
    if (_photoRequired && _photo == null) {
      setState(() => _error = tr(
          context, 'A photo is required.', 'لازم تصوّر صورة.'));
      return;
    }
    Navigator.pop(context, {
      if (value != null) 'value': value,
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      if (_photo != null) 'photo_data': _photo!.data,
      if (_photo != null) 'photo_filename': _photo!.filename,
    });
  }

  @override
  Widget build(BuildContext context) {
    final unit = str(widget.item['reading_unit']);
    final lo = widget.item['reading_min'];
    final hi = widget.item['reading_max'];
    return Padding(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(str(widget.item['title']),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            if (_isReading) ...[
              TextField(
                controller: _value,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: tr(context, 'Reading', 'القراية'),
                  suffixText: unit,
                  helperText: (lo != null || hi != null)
                      ? '${tr(context, 'Expected', 'المفروض')} ${lo ?? ''} - ${hi ?? ''}'
                      : null,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _note,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: tr(context, 'Note (optional)', 'ملاحظة (اختياري)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(children: [
              OutlinedButton.icon(
                onPressed: () => _pick(ImageSource.camera),
                icon: const Icon(Icons.photo_camera),
                label: Text(_photoRequired
                    ? tr(context, 'Photo (required)', 'صورة (لازم)')
                    : tr(context, 'Photo', 'صورة')),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: tr(context, 'From gallery', 'من المعرض'),
                onPressed: () => _pick(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
              ),
              if (_photo != null) ...[
                const Icon(Icons.check_circle, color: Colors.green),
                IconButton(
                  tooltip: tr(context, 'Remove photo', 'شيل الصورة'),
                  onPressed: () => setState(() => _photo = null),
                  icon: const Icon(Icons.close),
                ),
              ],
            ]),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _submit,
              child: Text(tr(context, 'Mark done', 'علّمها تمام')),
            ),
          ],
        ),
      ),
    );
  }
}
