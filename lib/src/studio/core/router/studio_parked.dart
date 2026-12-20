import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/studio_models.dart';
import '../../features/session/data/me_profile_x.dart';
import '../roles/studio_role.dart';

/// Pages the team does not use for now (founder's decision, 20 Dec 2026).
/// Their code and routes stay registered; nothing in the app links to them
/// and a non-founder who types one of the addresses lands on Today. The
/// founder reaches them only through `/more/parked` or by typing the address.
///
/// To un-park a page, remove its prefix here (and put its entry point back).
const parkedRoutePrefixes = <String>[
  // Make: the board, the list, Shoots (list, new, detail, edit, on set) and
  // My ideas. `/make/piece/:id/add-version` is a function, not a page: it is
  // redirected to the Library before this check (see [studioParkedRedirect]).
  '/make',
  '/shoots',
  '/inbox/my-ideas',
  // Paid pages of More.
  '/more/paid',
  '/paid',
  // Results and Reports.
  '/more/results',
  '/results',
  '/more/reports',
  '/reports',
  // Notifications and their settings.
  '/more/notifications',
  '/inbox/notifications',
];

/// True while the pages are parked (production). A test of a parked page's own
/// screens turns it off; un-parking for good is [parkedRoutePrefixes].
final studioParkingOnProvider = Provider<bool>((ref) => true);

/// The page that lists every parked page. Linked from nowhere.
const parkedRoute = '/more/parked';

/// The new address of Add version (it lived under Make).
String libraryAddVersionPath(String pieceId) =>
    '/library/piece/$pieceId/add-version';

bool _hasPrefix(String path, String prefix) =>
    path == prefix || path.startsWith('$prefix/');

/// True when [location] (a path, with or without a query) is one of the
/// parked pages. Add version is not: it is a function that moved to the
/// Library.
bool isParkedPath(String location) {
  final path = Uri.parse(location).path;
  if (RegExp(r'^/(make/piece|pieces)/[^/]+/add-version$').hasMatch(path)) {
    return false;
  }
  for (final p in parkedRoutePrefixes) {
    if (_hasPrefix(path, p)) return true;
  }
  return false;
}

/// True when [location] is the Parked page itself.
bool isParkedPage(String location) => Uri.parse(location).path == parkedRoute;

/// Only the founder opens the parked pages.
bool canOpenParked(MeProfile? me) =>
    me != null && (me.isFounder || me.primaryRole == StudioRole.founder);

/// Where a typed address goes: null to let it open, otherwise the address to
/// send the person to. Non-founders never reach a parked page or Parked.
String? studioParkedRedirect(MeProfile me, String location) {
  if (canOpenParked(me)) return null;
  if (isParkedPath(location) || isParkedPage(location)) return '/today';
  return null;
}
