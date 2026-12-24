// The background refresh opens its own connection to the database file. While
// it was writing, every read from the app failed at once with "database is
// locked" (Sentry FLUTTER-A, C, E, J), three of them during startup.

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('a read waits for the other connection to finish writing', () async {
    final dir = Directory.systemTemp.createTempSync('pf_lock');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/db.sqlite');

    final seed = AppDatabase.forTesting(NativeDatabase(file));
    await seed.metaDao.set('k', 'before');
    await seed.close();

    // A background isolate, as in the app: waiting must not block this one.
    final db = AppDatabase.forTesting(
      NativeDatabase.createInBackground(
        file,
        setup: AppDatabase.configureConnection,
      ),
    );
    addTearDown(db.close);
    expect(await db.metaDao.get('k'), 'before');

    final other = sqlite3.open(file.path);
    addTearDown(other.dispose);
    other.execute('BEGIN EXCLUSIVE');
    other.execute("UPDATE app_meta SET value = 'after' WHERE key = 'k'");

    final read = db.metaDao.get('k');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    other.execute('COMMIT');
    expect(await read, 'after');
  });
}
