import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/user_service.dart';
import '../data/fleet_repository.dart';
import '../data/models/courier_tracking_models.dart';
import 'fleet_providers.dart';

/// How often a selected courier's path is re-read on the live map.
const Duration kSelectedRouteRefresh = Duration(seconds: 60);

/// Midnight of [value]'s day, so two calls on one day share a cache key.
DateTime fleetDateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

/// Identifies one courier's day for `get_route`.
class CourierDayKey {
  CourierDayKey({
    required this.partyType,
    required this.party,
    required DateTime date,
  }) : date = fleetDateOnly(date);

  final String partyType;
  final String party;
  final DateTime date;

  @override
  bool operator ==(Object other) =>
      other is CourierDayKey &&
      other.partyType == partyType &&
      other.party == party &&
      other.date == date;

  @override
  int get hashCode => Object.hash(partyType, party, date);

  @override
  String toString() => 'CourierDayKey($partyType, $party, ${fleetApiDate(date)})';
}

/// One courier's day. Auto-disposed: leaving the screen (or changing the
/// selection) drops the cached path instead of holding a day of points.
final courierRouteProvider = FutureProvider.autoDispose
    .family<CourierRoute, CourierDayKey>((ref, key) async {
      // Same gate as the live map. Refusing here means a non-manager never
      // even reaches the endpoint, instead of being told "no" by it.
      if (!ref.watch(canViewLiveCourierMapProvider)) {
        throw const FleetPermissionDeniedException();
      }
      return ref
          .watch(fleetRepositoryProvider)
          .getCourierRoute(
            partyType: key.partyType,
            party: key.party,
            date: key.date,
          );
    });

/// Every courier's day summary for a date (midnight-normalised).
final courierDaySummaryProvider = FutureProvider.autoDispose
    .family<List<CourierDaySummary>, DateTime>((ref, date) async {
      if (!ref.watch(canViewLiveCourierMapProvider)) {
        throw const FleetPermissionDeniedException();
      }
      final rows = await ref
          .watch(fleetRepositoryProvider)
          .getCourierDaySummary(
            date: fleetDateOnly(date),
            branch: ref.watch(fleetBranchFilterProvider),
          );
      return sortDaySummaries(rows);
    });
