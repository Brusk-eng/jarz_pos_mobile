import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_routes.dart';
import '../data/fleet_repository.dart';

/// Query parameters understood by the day-replay route.
abstract final class CourierDayParams {
  static const partyType = 'party_type';
  static const party = 'party';
  static const date = 'date';
  static const name = 'name';

  /// Optional `HH:MM[:SS]` or full timestamp to scrub to on open.
  static const at = 'at';
}

/// `/fleet/day?...` for one courier's day.
String courierDayReplayLocation({
  String? partyType,
  String? party,
  required DateTime date,
  String? name,
  DateTime? at,
}) {
  final at0 = at;
  return Uri(
    path: AppRoutes.fleetDay,
    queryParameters: {
      if ((partyType ?? '').isNotEmpty) CourierDayParams.partyType: partyType,
      if ((party ?? '').isNotEmpty) CourierDayParams.party: party,
      CourierDayParams.date: fleetApiDate(date),
      if ((name ?? '').isNotEmpty) CourierDayParams.name: name,
      if (at0 != null)
        CourierDayParams.at:
            '${fleetApiDate(at0)} '
            '${at0.hour.toString().padLeft(2, '0')}:'
            '${at0.minute.toString().padLeft(2, '0')}:'
            '${at0.second.toString().padLeft(2, '0')}',
    },
  ).toString();
}

/// Opens the replay screen; a no-op outside a GoRouter (widget tests).
void openCourierDayReplay(
  BuildContext context, {
  String? partyType,
  String? party,
  required DateTime date,
  String? name,
  DateTime? at,
}) {
  final router = GoRouter.maybeOf(context);
  router?.push(
    courierDayReplayLocation(
      partyType: partyType,
      party: party,
      date: date,
      name: name,
      at: at,
    ),
  );
}

/// Parses the `date` query parameter; today when absent or malformed.
DateTime parseCourierDayDate(String? raw) {
  final parsed = DateTime.tryParse((raw ?? '').trim());
  final value = parsed ?? DateTime.now();
  return DateTime(value.year, value.month, value.day);
}

/// Parses the `at` parameter against [date]: a full timestamp, or a bare
/// `HH:MM[:SS]` on that day.
DateTime? parseCourierDayAt(String? raw, DateTime date) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return null;
  final full = DateTime.tryParse(text);
  if (full != null) return full;
  final parts = text.split(':').map(int.tryParse).toList();
  if (parts.isEmpty || parts.any((p) => p == null)) return null;
  return DateTime(
    date.year,
    date.month,
    date.day,
    parts[0]!,
    parts.length > 1 ? parts[1]! : 0,
    parts.length > 2 ? parts[2]! : 0,
  );
}
