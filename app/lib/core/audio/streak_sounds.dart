// lib/core/audio/streak_sounds.dart
//
// When a milestone is celebrated instead of the usual feedback:
//   - right answers in a row: the 5th, 10th, 20th, then every 10th;
//   - day streaks: the first time Home shows a milestone day count;
//   - readiness: the first time Home shows a higher stage than before.
// What each one sounds and feels like is in core/feedback/pf_feedback.dart.

import '../database/daos/meta_dao.dart';

/// Day-streak milestones that earn the streak sound.
const streakDayMilestones = {3, 7, 14, 30, 50, 100, 365};

/// AppMeta key holding the last day-streak value already celebrated, so a
/// milestone plays once, not on every visit to Home that day.
const streakCelebratedKey = 'sound.streak_celebrated';

bool isInARowMilestone(int inARow) =>
    inARow == 5 || inARow == 10 || (inARow >= 20 && inARow % 10 == 0);

/// True the first time a milestone [days] value is seen; records it so the
/// same milestone never plays twice.
Future<bool> claimStreakMilestone(MetaDao meta, int days) async {
  if (!streakDayMilestones.contains(days)) return false;
  if (await meta.get(streakCelebratedKey) == '$days') return false;
  await meta.set(streakCelebratedKey, '$days');
  return true;
}

/// AppMeta key holding the highest readiness stage (its index) already
/// seen on Home.
const stageCelebratedKey = 'feedback.stage_celebrated';

/// True when [stageIndex] is higher than any stage seen before. The first
/// stage ever seen is recorded quietly: it is where the student started,
/// not something they reached. A stage that drops and comes back does not
/// celebrate twice.
Future<bool> claimStageMilestone(MetaDao meta, int stageIndex) async {
  final stored = int.tryParse(await meta.get(stageCelebratedKey) ?? '');
  if (stored != null && stageIndex <= stored) return false;
  await meta.set(stageCelebratedKey, '$stageIndex');
  return stored != null;
}
