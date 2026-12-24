// The mock exam taken on the phone, and which kind of attempt the server is
// asked for. The first finished one is the baseline later ones are measured
// against, so a mix-up here spoils the before-and-after comparison.
//
// ignore_for_file: depend_on_referenced_packages

import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/sync/sync_engine.dart';
import 'package:politiface/features/fcle/application/fcle_providers.dart';
import 'package:politiface/features/fcle/application/mock_session_provider.dart';
import 'package:politiface/features/fcle/data/question_bank_loader.dart';
import 'package:politiface/features/fcle/domain/fcle_question.dart';
import 'package:politiface/features/fcle/domain/mock_engine.dart';
import 'package:politiface/features/fcle/domain/mock_session.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/sync/fake_supabase.dart';

final _bank = QuestionBank({
  for (final d in FcleDomain.values)
    d: [
      for (var i = 0; i < 20; i++)
        FcleQuestion(
          id: '${d.code}-$i',
          domain: d,
          stem: 'Question $i of ${d.code}?',
          options: const [
            FcleOption(key: 'a', text: 'A'),
            FcleOption(key: 'b', text: 'B'),
          ],
          answerKey: 'b',
          explanation: 'Because b.',
          citation: 'https://example.gov',
          difficulty: 3,
        ),
    ],
});

class _SignedIn extends Fake implements SyncTransport {
  @override
  bool get isSignedIn => true;
}

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('a mock taken on the phone records, sends and grades every answer',
      () async {
    final sent = <String, String>{};
    var ticks = 0;
    final session = LocalMockSession(
      assembly: const MockEngine().assemble(_bank, random: Random(1)),
      dao: db.fcleAnswersDao,
      enqueueAnswer: ({required serverQuestionId, required chosenKey}) async =>
          sent[serverQuestionId] = chosenKey,
      onAnswerRecorded: () => ticks++,
      serverIdOf: (id) => 'server:$id',
    );
    expect(session.isServerBacked, isFalse);

    final [first, second, ...] = session.questions;
    await session.submit(first, 'b');
    await session.submit(second, 'a');

    expect(sent, {'server:${first.id}': 'b', 'server:${second.id}': 'a'});
    expect(ticks, 2);
    final rows = await db.select(db.fcleAnswers).get();
    expect([for (final r in rows) r.correct], [true, false]);
    expect(rows.every((r) => r.inMock), isTrue);
    expect((await session.finish()).score, 1);
  });

  test('the first finished server mock is the baseline, later ones practice',
      () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final server = FakeSupabase();
    const assemble = 'POST /rest/v1/rpc/assemble_mock';
    server.answers[assemble] = (400, {'code': 'P0001', 'message': 'no bank'});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      publishableKey: 'test-anon-key',
      httpClient: server.network,
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
    );
    addTearDown(Supabase.instance.dispose);

    Future<Object?> askedFor() async {
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          syncEngineProvider.overrideWithValue(SyncEngine(db, _SignedIn())),
          questionBankProvider.overrideWith((ref) async => _bank),
          practiceBankProvider.overrideWith((ref) async => _bank),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(mockSessionProvider, (_, __) {});
      final session = await container.read(mockSessionProvider.future);
      sub.close();
      // The server said no, so the student still gets a mock.
      expect(session.isServerBacked, isFalse);
      expect(session.questions, hasLength(80));
      return server.sentBodies[assemble]!['p_kind'];
    }

    expect(await askedFor(), 'baseline');
    await db.metaDao.set(kCompletedServerMocksMetaKey, '1');
    expect(await askedFor(), 'practice');
  });
}
