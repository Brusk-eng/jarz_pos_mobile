import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/studio_enums.dart';
import '../../../data/models/studio_models.dart';
import '../../calendar/state/cairo_time.dart';
import '../data/paid_repository.dart';

/// How many of the newest rounds the founder's read-only Paid screen opens.
const int paidResultsRounds = 6;

/// What an ad did, in the three words the founder reads: it won, it was
/// retired, or it is still running.
enum PaidOutcome { winner, retired, running }

PaidOutcome outcomeOf(PaidAd ad) => switch (ad.state) {
  AdState.winner || AdState.inScale => PaidOutcome.winner,
  AdState.off => PaidOutcome.retired,
  _ => PaidOutcome.running,
};

/// The sums over a set of ads that have numbers.
class PaidTotals {
  const PaidTotals({
    required this.ads,
    required this.spend,
    required this.purchases,
  });

  /// Ads that have numbers (an ad with none has not run yet).
  final int ads;
  final int spend;
  final int purchases;

  /// EGP per purchase, null with no purchase.
  int? get cpa => purchases > 0 ? (spend / purchases).round() : null;

  static PaidTotals of(Iterable<PaidRound> rounds) {
    var ads = 0, spend = 0, purchases = 0;
    for (final r in rounds) {
      for (final a in r.ads) {
        final n = a.numbers;
        if (n == null) continue;
        ads += 1;
        spend += n.spend;
        purchases += n.purchases;
      }
    }
    return PaidTotals(ads: ads, spend: spend, purchases: purchases);
  }
}

/// The newest rounds with their ads and numbers: the read-only Paid screen.
/// Built from the two existing reads (`paid.overview`, `paid.round_get`).
final paidResultsProvider = FutureProvider.autoDispose<List<PaidRound>>((
  ref,
) async {
  final repo = ref.watch(paidRepositoryProvider);
  final overview = await repo.overview();
  final briefs = [...overview.rounds]
    ..sort((a, b) => b.launchDate.compareTo(a.launchDate));
  final today = CairoTime.date(CairoTime.now());
  final launched = [
    for (final b in briefs)
      if (b.launchDate.compareTo(today) <= 0) b,
  ].take(paidResultsRounds);
  return Future.wait([for (final b in launched) repo.round(b.code)]);
});

/// The one-line card on Today: the rounds launched in the last 7 days, or the
/// latest round when none was.
class PaidWeek {
  const PaidWeek({required this.rounds, required this.thisWeek});

  final List<PaidRound> rounds;

  /// False when no round was launched in the last 7 days and the card shows
  /// the latest one instead.
  final bool thisWeek;

  PaidTotals get totals => PaidTotals.of(rounds);
}

final paidWeekProvider = FutureProvider.autoDispose<PaidWeek?>((ref) async {
  final repo = ref.watch(paidRepositoryProvider);
  final overview = await repo.overview();
  final now = CairoTime.now();
  final today = CairoTime.date(now);
  final weekAgo = CairoTime.date(CairoTime.addDays(now, -7));
  final launched = [
    for (final b in overview.rounds)
      if (b.launchDate.compareTo(today) <= 0) b,
  ]..sort((a, b) => b.launchDate.compareTo(a.launchDate));
  if (launched.isEmpty) return null;
  final recent = [
    for (final b in launched)
      if (b.launchDate.compareTo(weekAgo) >= 0) b,
  ];
  final pick = recent.isNotEmpty ? recent : [launched.first];
  final rounds = await Future.wait([for (final b in pick) repo.round(b.code)]);
  return PaidWeek(rounds: rounds, thisWeek: recent.isNotEmpty);
});
