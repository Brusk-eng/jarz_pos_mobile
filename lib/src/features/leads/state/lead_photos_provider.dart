import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/leads_repository.dart';

/// Google Maps photos for one lead, keyed by the lead's `name`.
///
/// Auto-disposed on purpose: the photo URLs are short-lived and each lookup is
/// billed, so the strip fetches once per screen opening and lets go when the
/// screen closes. A detail refresh (saving notes, contacts) rebuilds the body
/// but keeps this provider alive, so it does not fetch again. Never cached to
/// Hive.
final leadPhotosProvider = FutureProvider.autoDispose
    .family<LeadPhotos, String>((ref, leadName) {
      return ref.read(leadsRepositoryProvider).getLeadPhotos(leadName);
    });
