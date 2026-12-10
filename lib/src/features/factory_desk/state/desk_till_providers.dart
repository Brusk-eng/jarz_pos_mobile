import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../pos/state/factory_fulfilment_providers.dart';
import '../data/factory_desk_repository.dart';
import '../models/desk_till_models.dart';

/// The Factory Desk till as the server sees it (balance, last count,
/// `can_count`). Cached for the session; the screen refreshes it.
final deskTillStatusProvider = FutureProvider<DeskTillStatus>((ref) {
  return ref.watch(factoryDeskRepositoryProvider).getTillStatus();
});

/// The last till counts, newest first as the server sends them.
final deskTillCountsProvider = FutureProvider<List<DeskTillCount>>((ref) {
  return ref.watch(factoryDeskRepositoryProvider).getTillCounts();
});

/// Whether the side menu offers "Factory Desk till": only when the desk is
/// on (an older server never says so, and the till is never asked about) and
/// the server answers `can_count: true`. Any failure hides the entry.
final deskTillMenuVisibleProvider = Provider<bool>((ref) {
  final deskEnabled = ref
      .watch(factoryFulfilmentConfigProvider)
      .maybeWhen(data: (config) => config.deskEnabled, orElse: () => false);
  if (!deskEnabled) return false;
  return ref
      .watch(deskTillStatusProvider)
      .maybeWhen(data: (status) => status.canCount, orElse: () => false);
});
