import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/studio/data/fake/studio_fixtures.g.dart';
import 'package:jarz_pos/src/studio/data/models/studio_enums.dart';
import 'package:jarz_pos/src/studio/data/models/studio_models.dart';

/// Contract 1.13 on the wire: the stage Rejected, the rejected fields, the
/// count an older server leaves out, and the paid view.
void main() {
  Map<String, dynamic> fixture(String name) =>
      jsonDecode(studioFixtures[name]!) as Map<String, dynamic>;

  test('the stage Rejected has its wire value, unknown ones do not break', () {
    expect(PieceStage.rejected.wire, 'Rejected');
    final json = fixture('pieces.reject');
    expect(StudioPiece.fromJson(json).stage, PieceStage.rejected);
    final other = {...json, 'stage': 'Archived next year'};
    expect(StudioPiece.fromJson(other).stage, PieceStage.unknown);
  });

  test('a rejected piece carries its reason, who and when', () {
    final p = StudioPiece.fromJson(fixture('pieces.reject'));
    expect(p.rejected, startsWith('Founder / co-founder trial footage'));
    expect(p.rejectedBy, isNotNull);
    expect(p.rejectedAt, isNotNull);
    expect(p.actions, contains('unreject'));
    final back = StudioPiece.fromJson(fixture('pieces.unreject'));
    expect(back.stage, isNot(PieceStage.rejected));
    expect(back.rejected, isNull);
  });

  test('a summary and a piece decode without the new keys (older server)', () {
    final json = fixture('pieces.get')
      ..remove('rejected')
      ..remove('rejected_by')
      ..remove('rejected_at');
    final p = StudioPiece.fromJson(json);
    expect(p.rejected, isNull);
    expect(p.rejectedBy, isNull);
    final list = fixture('pieces.list');
    for (final i in list['items'] as List) {
      (i as Map).remove('rejected');
    }
    expect(PieceListPage.fromJson(list).items.first.rejected, isNull);
  });

  test('rejected_count reads 0 when the server leaves it out', () {
    final board = fixture('pieces.board')..remove('rejected_count');
    expect(PieceBoard.fromJson(board).rejectedCount, 0);
    final page = fixture('pieces.list')..remove('rejected_count');
    expect(PieceListPage.fromJson(page).rejectedCount, 0);
    // And the count when it is there.
    expect(
      PieceBoard.fromJson({
        ...fixture('pieces.board'),
        'rejected_count': 4,
      }).rejectedCount,
      4,
    );
    expect(
      PieceListPage.fromJson({
        ...fixture('pieces.list'),
        'rejected_count': 2,
      }).rejectedCount,
      2,
    );
  });

  test('unknown extra keys are ignored', () {
    final json = fixture('pieces.list')..['something_new'] = 1;
    expect(PieceListPage.fromJson(json).items, isNotEmpty);
  });

  test('the paid view: four groups, counts, figures, outcome', () {
    final v = PaidView.fromJson(fixture('pieces.paid_view'));
    expect(
      [v.ready.count, v.inAds.count, v.ranBefore.count, v.needsFix.count],
      [1, 1, 1, 1],
    );
    expect(v.since, '2026-11-01');
    final inAds = v.inAds.items.single;
    expect(inAds.figures!.spend, 700);
    expect(inAds.figures!.purchases, 7);
    expect(inAds.figures!.cpa, 100);
    expect(inAds.ads, 2);
    expect(v.ranBefore.items.single.outcome, 'stopped');
    expect(v.needsFix.items.single.verdict, VerdictLabel.fIX);
    expect(v.ready.items.single.figures, isNull);
  });

  test('every fixture piece summary carries rejected: null', () {
    final page = PieceListPage.fromJson(fixture('pieces.list'));
    expect(page.items.every((i) => i.rejected == null), isTrue);
  });
}
