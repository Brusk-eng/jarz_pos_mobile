import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/localization/localization_extensions.dart';
import '../../state/pos_notifier.dart';

/// "Ship from factory" for a B2B Supply order: the order stays booked under
/// the chosen branch, but its stock is drawn from the factory finished-goods
/// store. Hidden unless [PosState.canShipFromFactory] (factory enabled, this
/// user allowed, purpose B2B Supply).
class ShipFromFactorySwitch extends ConsumerWidget {
  const ShipFromFactorySwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(posNotifierProvider);
    if (!state.canShipFromFactory) return const SizedBox.shrink();
    final l10n = context.l10n;
    return SwitchListTile.adaptive(
      key: const ValueKey('ship-from-factory-switch'),
      contentPadding: EdgeInsets.zero,
      secondary: const Icon(Icons.factory_outlined),
      value: state.fulfilFromFactory,
      onChanged: state.isLoading
          ? null
          : (value) => ref
                .read(posNotifierProvider.notifier)
                .setFulfilFromFactory(value),
      title: Text(
        l10n.posShipFromFactory,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(l10n.posShipFromFactoryHint),
    );
  }
}
