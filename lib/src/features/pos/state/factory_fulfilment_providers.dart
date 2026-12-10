import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/factory_fulfilment_config.dart';
import '../data/repositories/pos_repository.dart';

/// The factory-fulfilment config for the side menu and the "Factory store"
/// setting. The repository already fails closed, so this never errors.
final factoryFulfilmentConfigProvider =
    FutureProvider<FactoryFulfilmentConfig>((ref) {
      return ref.watch(posRepositoryProvider).getFactoryFulfilmentConfig();
    });

/// Whether the side menu offers "Factory store": only on an explicit
/// `can_configure: true` from the server, the same server-driven gate as the
/// other admin entries whose permission only the backend knows.
final factoryStoreMenuVisibleProvider = Provider<bool>((ref) {
  return ref
      .watch(factoryFulfilmentConfigProvider)
      .maybeWhen(data: (config) => config.canConfigure, orElse: () => false);
});
