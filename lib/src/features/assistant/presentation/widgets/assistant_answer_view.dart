import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/assistant_models.dart';
import 'assistant_card_parts.dart';

/// The text answer of a stock question / unsupported request, with the stock
/// rows (if any) as a small table.
class AssistantAnswerView extends StatelessWidget {
  const AssistantAnswerView({super.key, required this.result});

  final AssistantInterpretResult result;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final headerStyle =
        theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700);
    Widget cell(String text, {TextStyle? style, bool ltr = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Text(
            text,
            style: style,
            textDirection: ltr ? TextDirection.ltr : null,
            textAlign: TextAlign.start,
          ),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  result.kind == AssistantKind.unsupported
                      ? Icons.info_outline
                      : (result.kind == AssistantKind.businessQuestion ||
                              result.kind == AssistantKind.ask
                          ? Icons.insights_outlined
                          : Icons.inventory_outlined),
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SelectableText(
                    result.answer ?? '',
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
              ],
            ),
            if (result.valueRows.isNotEmpty) ...[
              const SizedBox(height: 12),
              Table(
                key: const ValueKey('answer-value-rows'),
                columnWidths: const {
                  0: FlexColumnWidth(3),
                  1: IntrinsicColumnWidth(),
                },
                border: TableBorder(
                  horizontalInside: BorderSide(color: theme.dividerColor),
                ),
                children: [
                  for (final row in result.valueRows)
                    TableRow(
                      children: [
                        cell(row.label),
                        cell(
                          row.value,
                          ltr: true,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                ],
              ),
            ],
            if (result.rows.isNotEmpty) ...[
              const SizedBox(height: 12),
              Table(
                columnWidths: const {
                  0: FlexColumnWidth(3),
                  1: FlexColumnWidth(2),
                  2: IntrinsicColumnWidth(),
                },
                border: TableBorder(
                  horizontalInside: BorderSide(color: theme.dividerColor),
                ),
                children: [
                  TableRow(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                    ),
                    children: [
                      cell(l10n.assistantItemLabel, style: headerStyle),
                      cell(l10n.assistantWarehouseLabel, style: headerStyle),
                      cell(l10n.assistantQtyLabel, style: headerStyle),
                    ],
                  ),
                  for (final row in result.rows)
                    TableRow(
                      children: [
                        cell(row.displayName),
                        cell(row.warehouse ?? '—'),
                        cell(
                          [
                            assistantFormatQty(row.qty),
                            if (row.uom != null) row.uom!,
                          ].join(' '),
                          ltr: true,
                        ),
                      ],
                    ),
                ],
              ),
            ],
            if (result.tools.isNotEmpty)
              Theme(
                data: theme.copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: const ValueKey('answer-tools'),
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 4),
                  dense: true,
                  title: Text(
                    l10n.assistantHowIWorkedItOut,
                    style: theme.textTheme.labelLarge,
                  ),
                  children: [
                    for (final tool in result.tools)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: SelectableText(
                            tool.summary.isEmpty ? tool.name : tool.summary,
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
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
