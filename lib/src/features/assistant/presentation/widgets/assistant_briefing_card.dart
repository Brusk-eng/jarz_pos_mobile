import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';

/// The morning briefing: a titled block per topic, label / value rows.
class AssistantBriefingCard extends StatelessWidget {
  const AssistantBriefingCard({
    super.key,
    required this.briefing,
    required this.onClose,
  });

  final AssistantBriefing briefing;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    Widget rows(List<AssistantValueRow> list) => Column(
          children: [
            for (final row in list)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(row.label)),
                    const SizedBox(width: 8),
                    Text(
                      row.value,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
          ],
        );
    return Card(
      key: const ValueKey('briefing-card'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.wb_sunny_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.assistantBriefingTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: const ValueKey('briefing-close'),
                  tooltip: l10n.assistantBriefingClose,
                  icon: const Icon(Icons.close),
                  onPressed: onClose,
                ),
              ],
            ),
            if ((briefing.answer ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SelectableText(
                  briefing.answer!,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
            if (briefing.isEmpty) Text(l10n.assistantBriefingEmpty),
            for (final section in briefing.sections) ...[
              const Divider(height: 20),
              if (section.title.isNotEmpty)
                Text(section.title, style: theme.textTheme.titleSmall),
              rows(section.rows),
            ],
            if (briefing.sections.isEmpty && briefing.rows.isNotEmpty)
              rows(briefing.rows),
          ],
        ),
      ),
    );
  }
}
