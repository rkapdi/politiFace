import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/audio/streak_sounds.dart';

void main() {
  test('in-a-row milestones: 5, 10, 20, then every 10th', () {
    final hits = [
      for (var n = 1; n <= 50; n++)
        if (isInARowMilestone(n)) n,
    ];
    expect(hits, [5, 10, 20, 30, 40, 50]);
  });

  test('day milestones', () {
    expect(streakDayMilestones, containsAll([3, 7, 14, 30, 50, 100, 365]));
    expect(streakDayMilestones.contains(8), isFalse);
  });
}
