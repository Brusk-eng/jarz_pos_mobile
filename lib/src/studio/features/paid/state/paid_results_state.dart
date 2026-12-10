import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../calendar/state/cairo_time.dart';
import '../data/paid_repository.dart';

/// The two periods the results view switches between.
enum PaidPeriod { week, sinceNov }

/// First day of the "since" period: the start of the November push.
const String paidSinceDate = '2026-11-01';

/// The `since` the server is asked for. The last 7 days are today and the 6
/// days before, in Cairo time (the server reads the same window for `week`).
String paidSinceFor(PaidPeriod p, {DateTime? now}) => switch (p) {
  PaidPeriod.sinceNov => paidSinceDate,
  PaidPeriod.week => CairoTime.date(
    CairoTime.addDays(now ?? CairoTime.now(), -6),
  ),
};

/// The period the founder (or lead) picked on the results screen.
final paidPeriodProvider = StateProvider<PaidPeriod>(
  (ref) => PaidPeriod.sinceNov,
);

/// What ran in paid for a period (`paid.results`). The Today card and the
/// results screen share the 7-day answer.
final paidResultsProvider = FutureProvider.autoDispose
    .family<PaidResults, PaidPeriod>(
      (ref, period) => ref
          .watch(paidRepositoryProvider)
          .results(since: paidSinceFor(period)),
    );

/// Winners first, the rest in the order the server gave (most recent spend
/// first).
List<PaidCampaign> orderedCampaigns(Iterable<PaidCampaign> campaigns) => [
  ...campaigns.where((c) => c.kind == CampaignKind.winners),
  ...campaigns.where((c) => c.kind != CampaignKind.winners),
];

/// Every ad of every campaign, most spend first: the Today card's top list.
List<PaidAdResult> topAdsBySpend(PaidResults r, {int limit = 5}) {
  final all = [for (final c in r.campaigns) ...c.ads]
    ..sort((a, b) => b.figures.spend.compareTo(a.figures.spend));
  return all.take(limit).toList();
}

/// How many ads spent in the period.
int adCount(PaidResults r) => r.campaigns.fold(0, (n, c) => n + c.ads.length);
