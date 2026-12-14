import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/audio/streak_sounds.dart';
import 'package:politiface/core/database/drift/app_database.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('a milestone is claimed once, then stays quiet', () async {
    expect(await claimStreakMilestone(db.metaDao, 7), isTrue);
    expect(await claimStreakMilestone(db.metaDao, 7), isFalse);
  });

  test('non-milestone days never claim', () async {
    expect(await claimStreakMilestone(db.metaDao, 8), isFalse);
  });

  test('the next milestone claims again', () async {
    expect(await claimStreakMilestone(db.metaDao, 7), isTrue);
    expect(await claimStreakMilestone(db.metaDao, 14), isTrue);
  });

  test('a readiness stage celebrates only when it is a new high', () async {
    // The first stage ever seen is where the student started: quiet.
    expect(await claimStageMilestone(db.metaDao, 1), isFalse);
    // Seeing it again, or dropping back, stays quiet.
    expect(await claimStageMilestone(db.metaDao, 1), isFalse);
    expect(await claimStageMilestone(db.metaDao, 0), isFalse);
    // A higher stage celebrates once.
    expect(await claimStageMilestone(db.metaDao, 2), isTrue);
    expect(await claimStageMilestone(db.metaDao, 2), isFalse);
    // Falling to 1 and climbing back to 2 does not celebrate again.
    expect(await claimStageMilestone(db.metaDao, 1), isFalse);
    expect(await claimStageMilestone(db.metaDao, 2), isFalse);
    expect(await claimStageMilestone(db.metaDao, 3), isTrue);
  });
}
