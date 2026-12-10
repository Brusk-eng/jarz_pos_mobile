import 'package:flutter/material.dart';

import '../../data/models/studio_enums.dart';
import 'studio_tokens.dart';

/// The nine stages a piece moves through (SYSTEM_DESIGN section 3), plus the
/// terminal Rejected (never a board column, outside the path).
enum PieceStage {
  idea,
  script,
  toShoot,
  toEdit,
  inReview,
  approved,
  scheduled,
  posted,
  read,
  rejected;

  /// The server's stage name.
  String get apiName => switch (this) {
    PieceStage.idea => 'Idea',
    PieceStage.script => 'Script',
    PieceStage.toShoot => 'To shoot',
    PieceStage.toEdit => 'To edit',
    PieceStage.inReview => 'In review',
    PieceStage.approved => 'Approved',
    PieceStage.scheduled => 'Scheduled',
    PieceStage.posted => 'Posted',
    PieceStage.read => 'Read',
    PieceStage.rejected => 'Rejected',
  };
}

/// Ad-sell-judge verdicts.
enum Verdict { run, fix, drop }

/// Foreground / background pair for a chip.
class StatusColors {
  const StatusColors(this.foreground, this.background);

  final Color foreground;
  final Color background;
}

/// Early stages are quiet (plum on blush), the middle warms up, approved and
/// beyond turn green or plum, so a board reads left to right as progress.
const Map<PieceStage, StatusColors> stageColors = {
  PieceStage.idea: StatusColors(StudioColors.plumMuted, Color(0xFFF2EFF3)),
  PieceStage.script: StatusColors(
    StudioColors.deepPlum,
    StudioColors.softBlush,
  ),
  PieceStage.toShoot: StatusColors(Color(0xFF8A2F3B), Color(0xFFFBD9DE)),
  PieceStage.toEdit: StatusColors(Color(0xFF7A5A12), Color(0xFFF5E8CC)),
  PieceStage.inReview: StatusColors(Color(0xFF5A3E85), Color(0xFFE7DDF5)),
  PieceStage.approved: StatusColors(Color(0xFF1F6B4A), Color(0xFFD7EFE2)),
  PieceStage.scheduled: StatusColors(Color(0xFF1F5C7A), Color(0xFFD9ECF5)),
  PieceStage.posted: StatusColors(Colors.white, StudioColors.success),
  PieceStage.read: StatusColors(Colors.white, StudioColors.deepPlum),
  PieceStage.rejected: StatusColors(Color(0xFF6E6B7A), Color(0xFFE9E6EC)),
};

const Map<Verdict, StatusColors> verdictColors = {
  Verdict.run: StatusColors(Colors.white, StudioColors.success),
  Verdict.fix: StatusColors(Colors.white, StudioColors.warning),
  Verdict.drop: StatusColors(Colors.white, StudioColors.danger),
};

/// One colour per post state (`post_state`), none of them a stage colour:
/// green once posted, blue while scheduled, amber when it waits for an
/// Approve, neutral grey while it is being made, orange while it goes out,
/// red when it was missed or failed, faded grey when it will not post. All
/// pairs read on the light theme (text contrast 4.5:1 or better).
const Map<PostState, StatusColors> postStateColors = {
  PostState.posted: StatusColors(Colors.white, Color(0xFF2B7A55)),
  PostState.scheduled: StatusColors(Color(0xFF2B479A), Color(0xFFDDE6FB)),
  PostState.needsApproval: StatusColors(Color(0xFF7A4B00), Color(0xFFFFE6B0)),
  PostState.beingMade: StatusColors(Color(0xFF55526A), Color(0xFFECEAF0)),
  PostState.sending: StatusColors(Color(0xFF8F4509), Color(0xFFFCE2C8)),
  PostState.missed: StatusColors(Colors.white, StudioColors.danger),
  PostState.failed: StatusColors(Colors.white, StudioColors.danger),
  PostState.wontPost: StatusColors(Color(0xFF6E6B7A), Color(0xFFF3F1F4)),
  PostState.unknown: StatusColors(Color(0xFF6E6B7A), Color(0xFFF3F1F4)),
};
