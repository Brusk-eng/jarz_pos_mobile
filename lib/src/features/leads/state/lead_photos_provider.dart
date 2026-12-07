import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/leads_repository.dart';

/// How long a lead's photo answer outlives the strip that asked for it.
///
/// The lead detail body is rebuilt on every save (notes, contacts, address)
/// and the strip sits in a lazy list, so it is unmounted and remounted often.
/// Holding the answer for a while stops each of those from re-asking the
/// server. Kept well under the life of Google's short-lived photo URIs.
const leadPhotosKeepAlive = Duration(minutes: 10);

/// Google Maps photos for one lead, keyed by the lead's `name`.
///
/// Fetched only by the lead detail screen, and kept for [leadPhotosKeepAlive]
/// after the last listener goes away, so a detail refresh or scrolling the
/// header out of view does not fetch again. Never cached to Hive.
final leadPhotosProvider = FutureProvider.autoDispose
    .family<LeadPhotos, String>((ref, leadName) async {
      final photos = await ref
          .read(leadsRepositoryProvider)
          .getLeadPhotos(leadName);
      // Only a successful answer is held; a failure retries on the next open.
      final link = ref.keepAlive();
      final timer = Timer(leadPhotosKeepAlive, link.close);
      ref.onDispose(timer.cancel);
      return photos;
    });
