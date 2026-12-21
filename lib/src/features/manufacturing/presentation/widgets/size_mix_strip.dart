import 'package:flutter/material.dart';

import '../../data/models/production_suggestion.dart';
import 'production_format.dart';

/// "Last 14 days - sold vs made", one line per jar size, at the top of the
/// Daily tab. Hidden when the server sent no size mix (older server) or every
/// entry was malformed. Strings are inline AR/EN on purpose (no ARB edit).
class SizeMixStrip extends StatelessWidget {
  const SizeMixStrip({super.key, required this.entries});

  final List<SizeMixEntry> entries;

  static const _arSizes = {
    'Small': 'صغير',
    'Medium': 'وسط',
    'Large': 'كبير',
  };

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    String name(String size) => ar ? (_arSizes[size] ?? size) : size;

    Widget line(SizeMixEntry e) {
      final pct = ((e.gap ?? 0).abs() * 100).round();
      final under = e.isUnder;
      final over = e.isOver;
      final base = ar
          ? '${name(e.size)}: بعنا ${trimQty(e.sold)} · صنعنا ${trimQty(e.made)}'
          : '${name(e.size)}: sold ${trimQty(e.sold)} · made ${trimQty(e.made)}';
      String? cue;
      if (under) {
        cue = ar
            ? '${name(e.size)}: بتصنع أقل من المبيع بـ $pct٪'
            : '${name(e.size)}: making $pct% less than you sell';
      } else if (over) {
        cue = ar
            ? '${name(e.size)}: بتصنع أكتر من المبيع بـ $pct٪'
            : '${name(e.size)}: making $pct% more than you sell';
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(base, style: theme.textTheme.bodyMedium),
            if (cue != null)
              Row(
                children: [
                  Icon(
                    under ? Icons.warning_amber_rounded : Icons.info_outline,
                    size: 16,
                    color: under ? scheme.error : scheme.tertiary,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      cue,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: under ? scheme.error : scheme.tertiary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      );
    }

    return Container(
      key: const ValueKey('size-mix-strip'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ar ? 'آخر ١٤ يوم — المبيع مقابل المصنّع' : 'Last 14 days — sold vs made',
            style: theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          for (final e in entries) line(e),
        ],
      ),
    );
  }
}
