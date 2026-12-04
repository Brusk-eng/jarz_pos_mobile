import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/localization_extensions.dart';
import '../data/checklists_repository.dart';
import '../models/checklist_models.dart';
import 'checklist_labels.dart';

/// New / edit checkpoint. Answers the saved template on pop.
///
/// Only what the chosen frequency, target and response need is shown, so a
/// manager never fills a field that does nothing.
class ChecklistTemplateForm extends ConsumerStatefulWidget {
  final ChecklistContext checklistContext;
  final ChecklistTemplate? initial;

  const ChecklistTemplateForm({
    super.key,
    required this.checklistContext,
    this.initial,
  });

  @override
  ConsumerState<ChecklistTemplateForm> createState() =>
      _ChecklistTemplateFormState();
}

class _ChecklistTemplateFormState extends ConsumerState<ChecklistTemplateForm> {
  late final TextEditingController _title;
  late final TextEditingController _instructions;
  late final TextEditingController _unit;
  late final TextEditingController _min;
  late final TextEditingController _max;

  late String _frequency;
  late Set<String> _weekdays;
  String? _weekday;
  int? _monthDay;
  DateTime? _onceDate;
  TimeOfDay? _dueTime;
  late String _targetType;
  late Set<String> _locations;
  late Set<String> _users;
  late String _responseType;
  late bool _photoRequired;
  late bool _active;

  bool _saving = false;
  String? _error;

  ChecklistContext get ctx => widget.checklistContext;

  @override
  void initState() {
    super.initState();
    final t = widget.initial ?? const ChecklistTemplate();
    _title = TextEditingController(text: t.title);
    _instructions = TextEditingController(text: t.instructions);
    _unit = TextEditingController(text: t.readingUnit);
    _min = TextEditingController(
      text: t.readingMin == null ? '' : checklistFormatNumber(t.readingMin!),
    );
    _max = TextEditingController(
      text: t.readingMax == null ? '' : checklistFormatNumber(t.readingMax!),
    );
    _frequency = ChecklistFrequency.all.contains(t.frequency)
        ? t.frequency
        : ChecklistFrequency.daily;
    _weekdays = {...t.weekdays};
    _weekday = t.weekday;
    _monthDay = t.monthDay;
    _onceDate = t.onceDate;
    _dueTime = t.dueTime == null
        ? null
        : TimeOfDay(hour: t.dueTime!.hour, minute: t.dueTime!.minute);
    _targetType = t.targetType;
    _locations = {...t.locations};
    // A new checkpoint for a manager of exactly one place starts on it.
    if (widget.initial == null && ctx.manageLocations.length == 1) {
      _locations.add(ctx.manageLocations.single.location);
    }
    _users = {...t.users};
    _responseType = t.responseType;
    _photoRequired = t.photoRequired;
    _active = t.active;
  }

  @override
  void dispose() {
    _title.dispose();
    _instructions.dispose();
    _unit.dispose();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  bool get _isReading => _responseType == ChecklistResponseType.reading;
  bool get _targetsPeople => _targetType == ChecklistTargetType.person;

  /// The first problem with the form, or null when it can be sent.
  String? _validate() {
    final l10n = context.l10n;
    if (_title.text.trim().isEmpty) return l10n.checklistFormTitleRequired;
    switch (_frequency) {
      case ChecklistFrequency.weekly when _weekday == null:
      case ChecklistFrequency.monthly when _monthDay == null:
      case ChecklistFrequency.once when _onceDate == null:
        return l10n.checklistFormScheduleRequired;
    }
    if (_targetsPeople ? _users.isEmpty : _locations.isEmpty) {
      return l10n.checklistFormTargetRequired;
    }
    if (_isReading) {
      final min = checklistParseReading(_min.text);
      final max = checklistParseReading(_max.text);
      if ((_min.text.trim().isNotEmpty && min == null) ||
          (_max.text.trim().isNotEmpty && max == null)) {
        return l10n.checklistFormRangeInvalid;
      }
      if (min != null && max != null && min > max) {
        return l10n.checklistFormRangeInvalid;
      }
    }
    return null;
  }

  ChecklistTemplate _build() => ChecklistTemplate(
    name: widget.initial?.name,
    title: _title.text.trim(),
    instructions: _instructions.text.trim(),
    frequency: _frequency,
    weekdays: ChecklistWeekday.all.where(_weekdays.contains).toList(),
    weekday: _weekday,
    monthDay: _monthDay,
    onceDate: _onceDate,
    dueTime: _dueTime == null
        ? null
        : (hour: _dueTime!.hour, minute: _dueTime!.minute),
    targetType: _targetType,
    locations: _locations.toList(),
    users: _users.toList(),
    responseType: _responseType,
    readingUnit: _unit.text.trim(),
    readingMin: checklistParseReading(_min.text),
    readingMax: checklistParseReading(_max.text),
    photoRequired: _photoRequired,
    active: _active,
  );

  Future<void> _save() async {
    final problem = _validate();
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref
          .read(checklistsRepositoryProvider)
          .saveTemplate(_build());
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = checklistErrorMessage(context, e);
      });
    }
  }

  Future<void> _pickOnceDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _onceDate ?? checklistBusinessDate(now),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null) setState(() => _onceDate = picked);
  }

  Future<void> _pickDueTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _dueTime ?? const TimeOfDay(hour: 12, minute: 0),
    );
    if (picked != null) setState(() => _dueTime = picked);
  }

  Future<void> _pickUsers() async {
    final picked = await showDialog<Set<String>>(
      context: context,
      builder: (_) => _UserPickerDialog(users: ctx.manageUsers, selected: _users),
    );
    if (picked != null) setState(() => _users = picked);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);

    Widget section(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(
        text,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w800,
          color: theme.colorScheme.primary,
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.initial == null
              ? l10n.checklistNewTemplate
              : l10n.checklistEditTemplate,
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: Text(l10n.commonSave),
          ),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _saving,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            TextField(
              controller: _title,
              maxLength: 140,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: l10n.checklistFormTitle,
                hintText: l10n.checklistFormTitleHint,
              ),
            ),
            TextField(
              controller: _instructions,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(
                labelText: l10n.checklistFormInstructions,
              ),
            ),
            section(l10n.checklistFormHowOften),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                for (final f in ChecklistFrequency.all)
                  ButtonSegment(
                    value: f,
                    label: Text(checklistFrequencyLabel(l10n, f)),
                  ),
              ],
              selected: {_frequency},
              onSelectionChanged: (s) => setState(() => _frequency = s.first),
            ),
            const SizedBox(height: 12),
            if (_frequency == ChecklistFrequency.daily) ...[
              Text(l10n.checklistFormDailyDaysHint),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final d in ChecklistWeekday.all)
                    FilterChip(
                      label: Text(checklistWeekdayLabel(l10n, d)),
                      selected: _weekdays.contains(d),
                      onSelected: (v) => setState(
                        () => v ? _weekdays.add(d) : _weekdays.remove(d),
                      ),
                    ),
                ],
              ),
            ],
            if (_frequency == ChecklistFrequency.weekly)
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final d in ChecklistWeekday.all)
                    ChoiceChip(
                      label: Text(checklistWeekdayLabel(l10n, d)),
                      selected: _weekday == d,
                      onSelected: (_) => setState(() => _weekday = d),
                    ),
                ],
              ),
            if (_frequency == ChecklistFrequency.monthly)
              DropdownButtonFormField<int>(
                initialValue: _monthDay,
                decoration: InputDecoration(
                  labelText: l10n.checklistFormMonthDay,
                ),
                items: [
                  for (var d = 1; d <= 28; d++)
                    DropdownMenuItem(value: d, child: Text('$d')),
                ],
                onChanged: (v) => setState(() => _monthDay = v),
              ),
            if (_frequency == ChecklistFrequency.once)
              OutlinedButton.icon(
                onPressed: _pickOnceDate,
                icon: const Icon(Icons.event),
                label: Text(
                  _onceDate == null
                      ? l10n.checklistFormPickDate
                      : checklistDateText(l10n, _onceDate!),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _pickDueTime,
                    icon: const Icon(Icons.access_time),
                    label: Text(
                      _dueTime == null
                          ? l10n.checklistFormDueTimeNone
                          : l10n.checklistDueBy(
                              checklistTimeText(
                                l10n,
                                _dueTime!.hour,
                                _dueTime!.minute,
                              ),
                            ),
                    ),
                  ),
                ),
                if (_dueTime != null)
                  IconButton(
                    tooltip: l10n.commonClear,
                    icon: const Icon(Icons.clear),
                    onPressed: () => setState(() => _dueTime = null),
                  ),
              ],
            ),
            section(l10n.checklistFormWho),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ChecklistTargetType.location,
                  icon: const Icon(Icons.store_outlined),
                  label: Text(l10n.checklistTargetLocations),
                ),
                ButtonSegment(
                  value: ChecklistTargetType.person,
                  icon: const Icon(Icons.person_outline),
                  label: Text(l10n.checklistTargetPeople),
                ),
              ],
              selected: {_targetType},
              onSelectionChanged: (s) => setState(() => _targetType = s.first),
            ),
            const SizedBox(height: 8),
            if (!_targetsPeople)
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final l in ctx.manageLocations)
                    FilterChip(
                      avatar: Icon(
                        l.isFactory ? Icons.factory_outlined : Icons.store,
                        size: 18,
                      ),
                      label: Text(l.display),
                      selected: _locations.contains(l.location),
                      onSelected: (v) => setState(
                        () => v
                            ? _locations.add(l.location)
                            : _locations.remove(l.location),
                      ),
                    ),
                ],
              )
            else ...[
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final u in _users)
                    InputChip(
                      label: Text(ctx.userLabel(u)),
                      onDeleted: () => setState(() => _users.remove(u)),
                    ),
                ],
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _pickUsers,
                  icon: const Icon(Icons.person_add_alt),
                  label: Text(l10n.checklistFormChoosePeople),
                ),
              ),
            ],
            section(l10n.checklistFormAnswer),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: ChecklistResponseType.check,
                  icon: const Icon(Icons.check_box_outlined),
                  label: Text(l10n.checklistResponseCheck),
                ),
                ButtonSegment(
                  value: ChecklistResponseType.reading,
                  icon: const Icon(Icons.thermostat),
                  label: Text(l10n.checklistResponseReading),
                ),
              ],
              selected: {_responseType},
              onSelectionChanged: (s) =>
                  setState(() => _responseType = s.first),
            ),
            if (_isReading) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _unit,
                      maxLength: 20,
                      decoration: InputDecoration(
                        labelText: l10n.checklistFormUnit,
                        hintText: '°C',
                        counterText: '',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _min,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.checklistFormMin,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _max,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.checklistFormMax,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.photo_camera_outlined),
              title: Text(l10n.checklistFormPhotoRequired),
              value: _photoRequired,
              onChanged: (v) => setState(() => _photoRequired = v),
            ),
            if (widget.initial != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.power_settings_new),
                title: Text(l10n.checklistFormActive),
                value: _active,
                onChanged: (v) => setState(() => _active = v),
              ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(
                  color: checklistRed,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save),
                label: Text(l10n.commonSave),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UserPickerDialog extends StatefulWidget {
  final List<ChecklistUserRef> users;
  final Set<String> selected;
  const _UserPickerDialog({required this.users, required this.selected});

  @override
  State<_UserPickerDialog> createState() => _UserPickerDialogState();
}

class _UserPickerDialogState extends State<_UserPickerDialog> {
  late final Set<String> _selected = {...widget.selected};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final q = _query.trim().toLowerCase();
    final shown = widget.users
        .where(
          (u) =>
              q.isEmpty ||
              u.display.toLowerCase().contains(q) ||
              u.user.toLowerCase().contains(q),
        )
        .toList();
    return AlertDialog(
      title: Text(l10n.checklistFormChoosePeople),
      contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextField(
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: l10n.checklistFormSearch,
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (_, i) {
                  final u = shown[i];
                  return CheckboxListTile(
                    dense: true,
                    value: _selected.contains(u.user),
                    title: Text(u.display),
                    subtitle: u.fullName.isNotEmpty ? Text(u.user) : null,
                    onChanged: (v) => setState(
                      () => v == true
                          ? _selected.add(u.user)
                          : _selected.remove(u.user),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_selected),
          child: Text(l10n.commonDone),
        ),
      ],
    );
  }
}
