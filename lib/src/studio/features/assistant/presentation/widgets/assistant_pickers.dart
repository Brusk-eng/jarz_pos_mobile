import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/studio_tokens.dart';
import '../../data/assistant_models.dart';
import '../assistant_strings.dart';

/// A text field that keeps its own controller (so typing is not interrupted
/// when the draft behind it changes) and reports every edit.
class AssistantTextField extends StatefulWidget {
  const AssistantTextField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.maxLines = 1,
    this.keyboardType,
  });

  final String label;
  final String? value;
  final ValueChanged<String> onChanged;
  final int maxLines;
  final TextInputType? keyboardType;

  @override
  State<AssistantTextField> createState() => _AssistantTextFieldState();
}

class _AssistantTextFieldState extends State<AssistantTextField> {
  late final TextEditingController _c = TextEditingController(
    text: widget.value ?? '',
  );

  @override
  void didUpdateWidget(covariant AssistantTextField old) {
    super.didUpdateWidget(old);
    // A value changed from outside (a revised draft): follow it, but never
    // fight the person's typing.
    final v = widget.value ?? '';
    if (v != _c.text && v != (old.value ?? '')) _c.text = v;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
    child: TextField(
      controller: _c,
      minLines: 1,
      maxLines: widget.maxLines,
      keyboardType:
          widget.keyboardType ??
          (widget.maxLines > 1 ? TextInputType.multiline : TextInputType.text),
      decoration: InputDecoration(
        labelText: widget.label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      onChanged: widget.onChanged,
    ),
  );
}

/// A read-only "label: value" row that opens a picker or a dialog on tap.
class AssistantPickRow extends StatelessWidget {
  const AssistantPickRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.icon = Icons.arrow_drop_down,
    this.onClear,
  });

  final String label;
  final String? value;
  final VoidCallback onTap;
  final IconData icon;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final empty = (value ?? '').isEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: StudioSpacing.sm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            border: const OutlineInputBorder(),
            suffixIcon: !empty && onClear != null
                ? IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClear,
                  )
                : Icon(icon),
          ),
          child: Text(
            empty ? ' ' : value!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

/// What the searchable picker returns: a choice, or "none" (clear the field).
class AssistantPicked {
  const AssistantPicked(this.choice);
  final AssistantChoice? choice;
}

/// A searchable list in a bottom sheet. [loader] gets the search text ('' on
/// open) so a server-fed list (pieces) searches on the server; a fixed list
/// (people) filters locally.
Future<AssistantPicked?> showAssistantPicker(
  BuildContext context, {
  required String title,
  required Future<List<AssistantChoice>> Function(String q) loader,
  bool allowNone = true,
  bool searchable = true,
}) => showModalBottomSheet<AssistantPicked>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _PickerSheet(
    title: title,
    loader: loader,
    allowNone: allowNone,
    searchable: searchable,
  ),
);

/// A fixed list filtered by what is typed (people).
Future<List<AssistantChoice>> Function(String) localLoader(
  List<AssistantChoice> all,
) => (q) async {
  final n = q.trim().toLowerCase();
  if (n.isEmpty) return all;
  return [
    for (final c in all)
      if (c.name.toLowerCase().contains(n) || c.id.toLowerCase().contains(n)) c,
  ];
};

class _PickerSheet extends StatefulWidget {
  const _PickerSheet({
    required this.title,
    required this.loader,
    required this.allowNone,
    required this.searchable,
  });
  final String title;
  final Future<List<AssistantChoice>> Function(String q) loader;
  final bool allowNone;
  final bool searchable;

  @override
  State<_PickerSheet> createState() => _PickerSheetState();
}

class _PickerSheetState extends State<_PickerSheet> {
  List<AssistantChoice>? _items;
  Object? _error;
  Timer? _debounce;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    _load('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _load(String q) async {
    final seq = ++_seq;
    try {
      final r = await widget.loader(q);
      if (!mounted || seq != _seq) return;
      setState(() {
        _items = r;
        _error = null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = StudioAssistantStrings.of(context);
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 8),
              child: Text(widget.title, style: theme.textTheme.titleMedium),
            ),
            if (widget.searchable)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  key: const ValueKey('picker-search'),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    hintText: s.studioAssistantSearch,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (q) {
                    _debounce?.cancel();
                    _debounce = Timer(
                      const Duration(milliseconds: 250),
                      () => _load(q),
                    );
                  },
                ),
              ),
            Flexible(
              child: _error != null
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(s.errorText(_error)),
                    )
                  : _items == null
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        if (widget.allowNone)
                          ListTile(
                            key: const ValueKey('picker-none'),
                            dense: true,
                            leading: const Icon(Icons.block, size: 20),
                            title: Text(s.studioAssistantNone),
                            onTap: () => Navigator.of(
                              context,
                            ).pop(const AssistantPicked(null)),
                          ),
                        if (_items!.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(s.studioAssistantNoResults),
                          ),
                        for (final c in _items!)
                          ListTile(
                            key: ValueKey('pick-${c.id}'),
                            dense: true,
                            title: Text(
                              c.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: (c.sub ?? '').isEmpty
                                ? null
                                : Text(
                                    c.sub!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                            onTap: () =>
                                Navigator.of(context).pop(AssistantPicked(c)),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Multi-select (flavours): returns the chosen ids.
Future<List<String>?> showAssistantMultiPicker(
  BuildContext context, {
  required String title,
  required List<AssistantChoice> all,
  required List<String> selected,
}) => showModalBottomSheet<List<String>>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => _MultiSheet(title: title, all: all, selected: selected),
);

class _MultiSheet extends StatefulWidget {
  const _MultiSheet({
    required this.title,
    required this.all,
    required this.selected,
  });
  final String title;
  final List<AssistantChoice> all;
  final List<String> selected;

  @override
  State<_MultiSheet> createState() => _MultiSheetState();
}

class _MultiSheetState extends State<_MultiSheet> {
  late final Set<String> _on = {...widget.selected};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 20, 8),
          child: Text(widget.title, style: theme.textTheme.titleMedium),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final c in widget.all)
                CheckboxListTile(
                  key: ValueKey('multi-${c.id}'),
                  dense: true,
                  title: Text(c.name),
                  value: _on.contains(c.id),
                  onChanged: (v) => setState(() {
                    if (v == true) {
                      _on.add(c.id);
                    } else {
                      _on.remove(c.id);
                    }
                  }),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            key: const ValueKey('multi-done'),
            onPressed: () => Navigator.of(context).pop([
              for (final c in widget.all)
                if (_on.contains(c.id)) c.id,
            ]),
            child: Text(StudioAssistantStrings.of(context).studioAssistantPick),
          ),
        ),
      ],
    );
  }
}

/// `YYYY-MM-DD` through the platform date picker.
Future<String?> pickAssistantDate(BuildContext context, String? current) async {
  final now = DateTime.now();
  final init = DateTime.tryParse(current ?? '') ?? now;
  final d = await showDatePicker(
    context: context,
    initialDate: init,
    firstDate: DateTime(now.year - 1),
    lastDate: DateTime(now.year + 3),
  );
  if (d == null) return null;
  return '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// `HH:MM` through the platform time picker.
Future<String?> pickAssistantTime(BuildContext context, String? current) async {
  var h = 9, m = 0;
  final parts = (current ?? '').split(':');
  if (parts.length >= 2) {
    h = int.tryParse(parts[0]) ?? 9;
    m = int.tryParse(parts[1]) ?? 0;
  }
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: h.clamp(0, 23), minute: m.clamp(0, 59)),
  );
  if (t == null) return null;
  return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
}
