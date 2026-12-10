import 'package:flutter/material.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../data/models/pos_profile_type.dart';

/// "Factory desk": marks the Factory Desk profile wherever profiles are
/// picked or listed, so nobody mistakes it for a branch.
class FactoryDeskBadge extends StatelessWidget {
  const FactoryDeskBadge({super.key, this.dense = false});

  /// A smaller badge for tight rows (chips, list subtitles).
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: scheme.onTertiaryContainer,
      fontWeight: FontWeight.w600,
    );
    return Container(
      key: const ValueKey('factory-desk-badge'),
      padding: EdgeInsets.symmetric(
        horizontal: dense ? 6 : 8,
        vertical: dense ? 1 : 3,
      ),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.factory_outlined,
            size: dense ? 12 : 14,
            color: scheme.onTertiaryContainer,
          ),
          const SizedBox(width: 4),
          Text(context.l10n.factoryDeskBadge, style: textStyle),
        ],
      ),
    );
  }
}

/// The badge for [profile] when it is the Factory Desk, else nothing.
Widget? factoryDeskBadgeFor(
  Map<dynamic, dynamic>? profile, {
  bool dense = false,
}) => isFactoryDeskProfile(profile) ? FactoryDeskBadge(dense: dense) : null;
