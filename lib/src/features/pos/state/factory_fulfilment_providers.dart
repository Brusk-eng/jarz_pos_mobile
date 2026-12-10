import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/factory_fulfilment_config.dart';
import '../data/models/pos_profile_type.dart';
import '../data/repositories/pos_repository.dart';
import 'pos_notifier.dart';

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

/// The Factory Desk profile this user may book B2B Supply orders on, or null.
/// Drives "Book from factory" in B2B mode; an older server (no desk keys), a
/// failed call or a desk that is off all read as null and hide it.
final factoryDeskBookingProfileProvider = Provider<String?>((ref) {
  final config = ref.watch(factoryFulfilmentConfigProvider).valueOrNull;
  if (config == null || !config.canBookOnDesk) return null;
  return config.deskProfile!.trim();
});

/// The Factory Desk POS profile names the app knows: every profile
/// `get_pos_profiles` marks as the desk, plus the POS's config `desk_profile`.
/// Empty on an older server, so every card keeps the branch rules.
final factoryDeskProfileNamesProvider = Provider<Set<String>>((ref) {
  final List<Map<String, dynamic>> profiles;
  final String? configured;
  try {
    profiles = ref.watch(posNotifierProvider.select((s) => s.profiles));
    // The POS already holds the config (loaded at start); reading it here
    // costs no request, unlike the drawer's FutureProvider.
    configured = ref
        .watch(
          posNotifierProvider.select((s) => s.factoryFulfilment.deskProfile),
        )
        ?.trim();
  } catch (_) {
    // No POS state to read (a screen mounted on its own): every card keeps
    // the branch rules.
    return const <String>{};
  }
  final names = <String>{
    for (final profile in profiles)
      if (isFactoryDeskProfile(profile))
        profile['name']?.toString().trim() ?? '',
  };
  if (configured != null && configured.isNotEmpty) names.add(configured);
  names.remove('');
  return names;
});
