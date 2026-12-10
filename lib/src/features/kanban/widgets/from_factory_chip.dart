import 'package:flutter/material.dart';

import '../../../core/localization/localization_extensions.dart';

/// Marks a kanban card whose stock ships from the factory store while the
/// order itself stays on its branch (`from_factory` on the card payload).
class FromFactoryChip extends StatelessWidget {
  const FromFactoryChip({super.key});

  @override
  Widget build(BuildContext context) {
    const color = Colors.indigo;
    return Container(
      key: const ValueKey('from-factory-chip'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.factory_outlined, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            context.l10n.kanbanFromFactoryChip,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
