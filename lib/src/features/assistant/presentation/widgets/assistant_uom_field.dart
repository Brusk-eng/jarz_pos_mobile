import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';

/// The unit dropdown of a draft line: [units] with the line's own [value]
/// always present, or a dash while no unit is known.
class AssistantUomField extends StatelessWidget {
  const AssistantUomField({
    super.key,
    required this.value,
    required this.units,
    required this.onChanged,
    this.enabled = true,
  });

  final String? value;
  final List<String> units;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final all = <String>[...units];
    if (value != null && !all.contains(value)) all.insert(0, value!);
    final decoration = InputDecoration(
      isDense: true,
      labelText: l10n.assistantUomLabel,
      border: const OutlineInputBorder(),
    );
    if (all.isEmpty) {
      return InputDecorator(decoration: decoration, child: const Text('—'));
    }
    return DropdownButtonFormField<String>(
      key: ValueKey('uom-$value-${all.length}'),
      initialValue: value ?? all.first,
      isExpanded: true,
      isDense: true,
      decoration: decoration,
      items: [
        for (final u in all)
          DropdownMenuItem(
            value: u,
            child: Text(u, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: !enabled
          ? null
          : (v) {
              if (v != null) onChanged(v);
            },
    );
  }
}
