import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';

/// One member (single carton) of a [CartonGroupCard].
class CartonGroupMember {
  const CartonGroupMember({required this.number, required this.ticked});

  final int number;
  final bool ticked;
}

bool _isArabic(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

/// A run of identical cartons as ONE card: "4 × Large carton · full", the
/// carton numbers, the lines once ("... each"), and an expand chevron that
/// reveals one tickable row per carton. The group checkbox is tristate:
/// tapping it ticks every carton of the group, or unticks them all when all
/// are ticked. Strings are inline (not `.arb`) so this ships as a patch.
class CartonGroupCard extends StatefulWidget {
  const CartonGroupCard({
    super.key,
    required this.title,
    required this.numbersLabel,
    required this.lines,
    required this.members,
    required this.onToggleMember,
    required this.onToggleAll,
    required this.packedLabel,
  });

  final String title;

  /// "1–4" / "1, 3, 5".
  final String numbersLabel;

  /// Already formatted, e.g. `Blueberry Medium × 20`; "each" is added here.
  final List<String> lines;
  final List<CartonGroupMember> members;
  final void Function(int index) onToggleMember;
  final VoidCallback onToggleAll;

  /// "2 of 4 packed" builder, so packing and receiving word it their way.
  final String Function(int ticked, int total) packedLabel;

  @override
  State<CartonGroupCard> createState() => _CartonGroupCardState();
}

class _CartonGroupCardState extends State<CartonGroupCard> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final ar = _isArabic(context);
    final ticked = widget.members.where((m) => m.ticked).length;
    final total = widget.members.length;
    final all = ticked == total;
    final partial = ticked > 0 && !all;
    final each = ar ? 'كل كرتونة' : 'each';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      color: all ? theme.colorScheme.surfaceContainerHighest : null,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(4, 4, 4, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    tristate: true,
                    value: all ? true : (partial ? null : false),
                    onChanged: (_) => widget.onToggleAll(),
                    semanticLabel: l10n.replenishmentCartonPackedToggle,
                  ),
                  Expanded(
                    child: Opacity(
                      opacity: all ? 0.55 : 1,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              style: theme.textTheme.titleSmall?.copyWith(
                                decoration: all
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            Text(
                              '${ar ? 'الكراتين' : 'Cartons'} '
                              '${widget.numbersLabel}',
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: 4),
                            for (final line in widget.lines)
                              Text('$line $each'),
                            if (partial)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  widget.packedLabel(ticked, total),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 12, left: 8, right: 8),
                    child: Icon(_open ? Icons.expand_less : Icons.expand_more),
                  ),
                ],
              ),
            ),
          ),
          if (_open)
            for (var i = 0; i < widget.members.length; i++)
              InkWell(
                onTap: () => widget.onToggleMember(i),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(24, 0, 12, 0),
                  child: Row(
                    children: [
                      Checkbox(
                        value: widget.members[i].ticked,
                        onChanged: (_) => widget.onToggleMember(i),
                        visualDensity: VisualDensity.compact,
                        semanticLabel: l10n.replenishmentCartonPackedToggle,
                      ),
                      Text(
                        '${ar ? 'كرتونة' : 'Carton'} ${widget.members[i].number}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          decoration: widget.members[i].ticked
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}
