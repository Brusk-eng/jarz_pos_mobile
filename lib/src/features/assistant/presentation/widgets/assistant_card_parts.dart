import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat, NumberFormat;

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart' show AssistantOption;

/// Inline EN/AR pick for strings that are not in the ARB files (keeps these
/// card changes Shorebird-patchable).
String assistantText(BuildContext context, String en, String ar) =>
    Localizations.localeOf(context).languageCode == 'ar' ? ar : en;

/// Amber for "please look at this" (low confidence, unmatched, mismatch).
const Color kAssistantWarnColor = Color(0xFFB26A00);
const Color kAssistantWarnFill = Color(0xFFFFF4DC);

final DateFormat _wireDate = DateFormat('yyyy-MM-dd');

/// `YYYY-MM-DD` for the wire.
String assistantWireDate(DateTime date) => _wireDate.format(date);

DateTime? assistantParseDate(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  return DateTime.tryParse(value.trim());
}

/// A number without a trailing `.0` and at most three decimals.
String assistantFormatQty(double value) {
  if (value == value.roundToDouble()) return value.toInt().toString();
  return value
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'0+$'), '')
      .replaceFirst(RegExp(r'\.$'), '');
}

String assistantFormatMoney(double value) =>
    NumberFormat('#,##0.00', 'en').format(value);

/// Accepts Arabic-Indic digits and the Arabic decimal separator too.
double? assistantParseNumber(String text) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  final buffer = StringBuffer();
  for (final ch in text.trim().split('')) {
    final idx = arabic.indexOf(ch);
    if (idx >= 0) {
      buffer.write(idx);
    } else if (ch == '٫' || ch == ',') {
      buffer.write('.');
    } else {
      buffer.write(ch);
    }
  }
  return double.tryParse(buffer.toString());
}

/// A numeric text field that owns its controller. Give it a stable key (the
/// line id) so a deleted line does not hand its text to the next one.
class AssistantNumberField extends StatefulWidget {
  const AssistantNumberField({
    super.key,
    required this.label,
    required double this.value,
    required ValueChanged<double> this.onChanged,
    this.highlight = false,
    this.enabled = true,
  }) : onChangedOptional = null;

  /// A field whose value may be unknown (null shows empty, and clearing the
  /// text reports null instead of 0).
  const AssistantNumberField.optional({
    super.key,
    required this.label,
    required this.value,
    required ValueChanged<double?> this.onChangedOptional,
    this.highlight = false,
    this.enabled = true,
  }) : onChanged = null;

  final String label;
  final double? value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double?>? onChangedOptional;
  final bool highlight;
  final bool enabled;

  @override
  State<AssistantNumberField> createState() => _AssistantNumberFieldState();
}

class _AssistantNumberFieldState extends State<AssistantNumberField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value == null ? '' : assistantFormatQty(widget.value!),
  );

  /// The value this field last reported, so a rebuild with it does not
  /// rewrite what the user is mid-way through typing ("1." / "").
  late double? _lastEmitted = widget.value;

  @override
  void didUpdateWidget(covariant AssistantNumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != _lastEmitted) {
      _lastEmitted = widget.value;
      _controller.text = widget.value == null
          ? ''
          : assistantFormatQty(widget.value!);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      enabled: widget.enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,٫]')),
      ],
      textDirection: TextDirection.ltr,
      decoration: InputDecoration(
        isDense: true,
        labelText: widget.label,
        border: const OutlineInputBorder(),
        filled: widget.highlight,
        fillColor: widget.highlight ? kAssistantWarnFill : null,
      ),
      onChanged: (text) {
        final parsed = assistantParseNumber(text);
        if (widget.onChangedOptional != null) {
          _lastEmitted = parsed;
          widget.onChangedOptional!(parsed);
          return;
        }
        final value = parsed ?? 0;
        _lastEmitted = value;
        widget.onChanged!(value);
      },
    );
  }
}

/// A plain text field that owns its controller.
class AssistantTextField extends StatefulWidget {
  const AssistantTextField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.maxLines = 1,
    this.enabled = true,
  });

  final String label;
  final String? value;
  final ValueChanged<String> onChanged;
  final int maxLines;
  final bool enabled;

  @override
  State<AssistantTextField> createState() => _AssistantTextFieldState();
}

class _AssistantTextFieldState extends State<AssistantTextField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value ?? '',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      enabled: widget.enabled,
      minLines: 1,
      maxLines: widget.maxLines,
      decoration: InputDecoration(
        isDense: true,
        labelText: widget.label,
        border: const OutlineInputBorder(),
      ),
      onChanged: widget.onChanged,
    );
  }
}

/// A date shown as a field; tapping opens the date picker.
class AssistantDateField extends StatelessWidget {
  const AssistantDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.onClear,
    this.highlight = false,
  });

  final String label;

  /// `YYYY-MM-DD` or null.
  final String? value;
  final ValueChanged<String> onChanged;
  final bool enabled;

  /// Shows a clear button while a date is set (optional dates).
  final VoidCallback? onClear;

  /// Amber: the date is required and missing.
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final date = assistantParseDate(value);
    return InkWell(
      onTap: !enabled
          ? null
          : () async {
              final now = DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: date ?? now,
                firstDate: DateTime(now.year - 2),
                lastDate: DateTime(now.year + 1, 12, 31),
              );
              if (picked != null) onChanged(assistantWireDate(picked));
            },
      child: InputDecorator(
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          border: const OutlineInputBorder(),
          filled: highlight,
          fillColor: highlight ? kAssistantWarnFill : null,
          suffixIcon: onClear != null && value != null && enabled
              ? IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: onClear,
                )
              : const Icon(Icons.calendar_today_outlined, size: 18),
        ),
        child: Text(
          value ?? '—',
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.start,
        ),
      ),
    );
  }
}

/// The tappable "item / supplier" slot: the chosen name, or an amber
/// "Choose…" prompt with what was heard when nothing matched.
class AssistantPickTile extends StatelessWidget {
  const AssistantPickTile({
    super.key,
    required this.label,
    required this.value,
    required this.placeholder,
    required this.onTap,
    this.heard,
    this.subtitle,
    this.enabled = true,
    this.warn = false,
  });

  final String label;
  final String? value;
  final String placeholder;
  final VoidCallback onTap;
  final String? heard;
  final String? subtitle;
  final bool enabled;

  /// Amber even when set (a low-confidence match).
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final missing = value == null || value!.isEmpty;
    final amber = missing || warn;
    final theme = Theme.of(context);
    final lines = <String>[
      if (subtitle != null && subtitle!.isNotEmpty) subtitle!,
      if (heard != null && heard!.isNotEmpty && heard != value)
        l10n.assistantHeard(heard!),
    ];
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(4),
      child: InputDecorator(
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          border: const OutlineInputBorder(),
          enabledBorder: amber
              ? const OutlineInputBorder(
                  borderSide: BorderSide(
                    color: kAssistantWarnColor,
                    width: 1.5,
                  ),
                )
              : null,
          filled: amber,
          fillColor: amber ? kAssistantWarnFill : null,
          suffixIcon: Icon(
            missing ? Icons.search : Icons.edit_outlined,
            size: 18,
            color: amber ? kAssistantWarnColor : null,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              missing ? placeholder : value!,
              style: missing
                  ? theme.textTheme.bodyMedium?.copyWith(
                      color: kAssistantWarnColor,
                    )
                  : theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
            ),
            for (final line in lines)
              Text(
                line,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A rounded card around one draft line, amber-edged when it needs a look.
class AssistantLineCard extends StatelessWidget {
  const AssistantLineCard({
    super.key,
    required this.child,
    this.warn = false,
    this.onDelete,
    this.enabled = true,
  });

  final Widget child;
  final bool warn;
  final VoidCallback? onDelete;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsetsDirectional.fromSTEB(10, 8, 4, 10),
      decoration: BoxDecoration(
        color: warn ? kAssistantWarnFill.withValues(alpha: 0.5) : null,
        border: Border.all(
          color: warn ? kAssistantWarnColor : theme.dividerColor,
          width: warn ? 1.5 : 1,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: child),
          if (onDelete != null)
            IconButton(
              tooltip: l10n.commonDelete,
              icon: const Icon(Icons.delete_outline),
              onPressed: enabled ? onDelete : null,
            ),
        ],
      ),
    );
  }
}

/// Small amber "check this line" marker.
class AssistantCheckBadge extends StatelessWidget {
  const AssistantCheckBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 16, color: kAssistantWarnColor),
          const SizedBox(width: 4),
          Text(
            context.l10n.assistantCheckLine,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: kAssistantWarnColor),
          ),
        ],
      ),
    );
  }
}

/// Card title row.
class AssistantCardTitle extends StatelessWidget {
  const AssistantCardTitle({
    super.key,
    required this.icon,
    required this.title,
  });

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
        ],
      ),
    );
  }
}

/// A dropdown over [options]; the current [value] is always listed even when
/// the server sent something outside the list. Amber while a required value is
/// missing. [noneLabel] adds a "nothing" entry (optional fields).
class AssistantDropdownField extends StatelessWidget {
  const AssistantDropdownField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
    this.required = false,
    this.noneLabel,
    this.placeholder,
  });

  final String label;
  final String? value;
  final List<AssistantOption> options;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  final bool required;
  final String? noneLabel;
  final String? placeholder;

  @override
  Widget build(BuildContext context) {
    final current = value != null && value!.isNotEmpty ? value : null;
    final items = <DropdownMenuItem<String?>>[
      if (noneLabel != null)
        DropdownMenuItem<String?>(value: null, child: Text(noneLabel!)),
      for (final o in options)
        DropdownMenuItem<String?>(
          value: o.value,
          child: Text(o.label, overflow: TextOverflow.ellipsis),
        ),
      if (current != null && !options.any((o) => o.value == current))
        DropdownMenuItem<String?>(value: current, child: Text(current)),
    ];
    final missing = required && current == null;
    return DropdownButtonFormField<String?>(
      key: ValueKey('dd-$label-$current'),
      initialValue: current,
      isExpanded: true,
      hint: placeholder == null ? null : Text(placeholder!),
      decoration: InputDecoration(
        isDense: true,
        labelText: label,
        border: const OutlineInputBorder(),
        filled: missing,
        fillColor: missing ? kAssistantWarnFill : null,
        enabledBorder: missing
            ? const OutlineInputBorder(
                borderSide: BorderSide(color: kAssistantWarnColor, width: 1.5),
              )
            : null,
      ),
      items: items,
      onChanged: enabled ? onChanged : null,
    );
  }
}

/// The month `value` (`YYYY-MM`) picked from the last three months, this one
/// and the next. [now] is injectable for tests.
class AssistantMonthField extends StatelessWidget {
  const AssistantMonthField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.now,
  });

  final String label;
  final String? value;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final DateTime? now;

  /// `YYYY-MM` for the 3 months before [now], [now]'s and the next.
  static List<String> monthChoices(DateTime now) {
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
    return [
      for (var offset = -3; offset <= 1; offset++)
        fmt(DateTime(now.year, now.month + offset)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final choices = monthChoices(now ?? DateTime.now());
    return AssistantDropdownField(
      label: label,
      value: value,
      required: true,
      enabled: enabled,
      options: [for (final m in choices) AssistantOption(value: m, label: m)],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

/// An amber note box inside a card.
class AssistantNoticeBox extends StatelessWidget {
  const AssistantNoticeBox({super.key, required this.text, this.children});

  final String text;
  final List<Widget>? children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: kAssistantWarnFill,
        border: Border.all(color: kAssistantWarnColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: kAssistantWarnColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(child: Text(text)),
            ],
          ),
          ...?children,
        ],
      ),
    );
  }
}
