import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/sync/restore_service.dart';
import 'package:politiface/features/daily_five/application/daily_five_providers.dart';
import 'package:politiface/features/duel/data/duel_store.dart';
import 'package:politiface/features/session/data/pending_session_store.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> seed() async {
    await db.metaDao.set(DuelStore.metaKey, '{"wins":3}');
    await db.metaDao.set(PendingSessionStore.metaKey, '{"x":1}');
    await db.metaDao.set(kAccountUidMetaKey, 'student-a');
    await db.metaDao.set(DailyFiveProgressStore.metaKey, '{"day":1}');
    await db.metaDao.set('settings.theme_mode', 'dark');
  }

  test('an account switch clears the Duel record and the unfinished session',
      () async {
    await seed();
    await wipeLocalUserState(db);
    expect(await db.metaDao.get(DuelStore.metaKey), isNull);
    expect(await db.metaDao.get(DailyFiveProgressStore.metaKey), isNull);
    expect(await db.metaDao.get(PendingSessionStore.metaKey), isNull);
    // The guard sets the new account right after; device settings stay.
    expect(await db.metaDao.get('settings.theme_mode'), 'dark');
  });

  test('a deleted account leaves nothing of the student on the phone',
      () async {
    await seed();
    await wipeAfterAccountDeletion(db);
    expect(await db.metaDao.get(DuelStore.metaKey), isNull);
    expect(await db.metaDao.get(PendingSessionStore.metaKey), isNull);
    expect(await db.metaDao.get(kAccountUidMetaKey), isNull);
    expect(await db.metaDao.get('settings.theme_mode'), 'dark');
  });
}
