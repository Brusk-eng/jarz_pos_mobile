import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';

/// The "Missing stock" panel of a production card: each short item with a
/// Make / Count choice, and the switch that decides whether confirm fixes
/// them. Quantities are the server's; only the switch and choices change.
class ShortageFixPanel extends StatelessWidget {
  const ShortageFixPanel({
    super.key,
    required this.fix,
    required this.onChanged,
    this.enabled = true,
  });

  final AssistantShortageFix fix;
  final ValueChanged<AssistantShortageFix> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border.all(color: kAssistantWarnColor),
        borderRadius: BorderRadius.circular(8),
      ),
      // The fill lives on a Material so the switch tile can paint on it.
      child: Material(
        color: kAssistantWarnFill,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: kAssistantWarnColor,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    l10n.assistantShortageTitle,
                    style: theme.textTheme.titleSmall,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final item in fix.items)
                _ItemRow(
                  key: ValueKey('shortage-${item.itemCode}'),
                  item: item,
                  method: fix.methodFor(item),
                  enabled: enabled,
                  onMethod: (m) => onChanged(fix.withChoice(item.itemCode, m)),
                ),
              SwitchListTile(
                key: const ValueKey('shortage-switch'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.assistantShortageSwitch),
                value: fix.enabled,
                onChanged: enabled
                    ? (v) => onChanged(fix.copyWith(enabled: v))
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({
    super.key,
    required this.item,
    required this.method,
    required this.enabled,
    required this.onMethod,
  });

  final AssistantShortageItem item;
  final String method;
  final bool enabled;
  final ValueChanged<String> onMethod;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final blocked = item.isBlocked;
    final choices = item.allowed.isEmpty ? [method] : item.allowed;
    final canPick =
        enabled && !blocked && !item.blockedMake && choices.length > 1;
    final batches = method == AssistantShortageMethod.make
        ? item.batches
        : null;
    final lines = <String>[
      l10n.assistantShortageMissing(
        assistantFormatQty(item.missing),
        item.uom ?? '',
      ),
      if (item.warehouse != null) item.warehouse!,
      if (batches != null)
        l10n.assistantApproxBatches(
          assistantFormatQty((batches * 100).round() / 100),
        ),
    ];
    return Opacity(
      opacity: blocked ? 0.55 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              item.itemName ?? item.itemCode,
              style: theme.textTheme.bodyMedium,
            ),
            Text(lines.join('  ·  '), style: theme.textTheme.bodySmall),
            if (blocked || item.blockedMake)
              Text(
                l10n.assistantShortageNeedsManager,
                key: ValueKey('shortage-blocked-${item.itemCode}'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: kAssistantWarnColor,
                ),
              ),
            const SizedBox(height: 4),
            SegmentedButton<String>(
              key: ValueKey('shortage-method-${item.itemCode}'),
              showSelectedIcon: false,
              segments: [
                for (final m in choices)
                  ButtonSegment(
                    value: m,
                    label: Text(
                      m == AssistantShortageMethod.make
                          ? l10n.assistantShortageMake
                          : l10n.assistantShortageCount,
                    ),
                  ),
              ],
              selected: {method},
              onSelectionChanged: canPick ? (s) => onMethod(s.first) : null,
            ),
            if (method == AssistantShortageMethod.make && item.raw.isNotEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16, top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.assistantShortageRawHint,
                      style: theme.textTheme.bodySmall,
                    ),
                    for (final r in item.raw)
                      Text(
                        '${r.itemName ?? r.itemCode}: '
                        '${l10n.assistantShortageMissing(assistantFormatQty(r.missing), r.uom ?? '')}',
                        key: ValueKey('shortage-raw-${r.itemCode}'),
                        style: theme.textTheme.bodySmall,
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
