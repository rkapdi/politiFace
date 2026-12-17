import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/database/daos/outbox_dao.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/sync/sync_engine.dart';

/// In-memory transport: records deliveries, fails on demand.
class FakeTransport implements SyncTransport {
  FakeTransport({this.signedIn = true});

  bool signedIn;

  /// When true every send fails transiently, so events stay queued.
  bool offline = false;
  final deliveredEvents = <OutboxEvent>[];
  List<String> get delivered => [for (final e in deliveredEvents) e.eventId];

  /// eventId -> error to throw. PermanentSyncError = server rejection;
  /// anything else = transient network failure.
  final failWith = <String, Exception>{};

  @override
  bool get isSignedIn => signedIn;

  Future<void> _send(OutboxEvent e) async {
    if (offline) throw Exception('network down');
    final err = failWith[e.eventId];
    if (err != null) throw err;
    deliveredEvents.add(e);
  }

  @override
  Future<void> sendAnswer(OutboxEvent e) => _send(e);
  @override
  Future<void> sendReview(OutboxEvent e) => _send(e);
  @override
  Future<void> sendSessionEvent(OutboxEvent e) => _send(e);
  @override
  Future<void> sendMockFinalize(OutboxEvent e) => _send(e);
  @override
  Future<void> upsertCardState(OutboxEvent e) => _send(e);
  @override
  Future<void> upsertAppState(OutboxEvent e) => _send(e);

  /// Content reports delivered, by payload. [reportError] fails the next
  /// direct or replayed report.
  final reports = <Map<String, Object?>>[];
  Exception? reportError;
  @override
  Future<void> submitContentReport(Map<String, Object?> payload) async {
    if (offline) throw Exception('network down');
    final err = reportError;
    if (err != null) throw err;
    reports.add(payload);
  }
}

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('uuidV4 has version and variant bits', () {
    final id = uuidV4();
    expect(
      id,
      matches(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      ),
    );
    expect(uuidV4(), isNot(id));
  });

  test('enqueue no-ops when signed out: nothing leaves the device', () async {
    final engine = SyncEngine(db, FakeTransport(signedIn: false));
    expect(engine.isActive, isFalse);
    await engine.enqueueSessionStart();
    expect(await db.outboxDao.pendingCount(), 0);
  });

  test('enqueue no-ops with no transport (unconfigured build)', () async {
    final engine = SyncEngine(db, null);
    expect(engine.isActive, isFalse);
    await engine.enqueueSessionStart();
    expect(await db.outboxDao.pendingCount(), 0);
  });

  test('signed in: enqueue + flush delivers and empties the outbox', () async {
    final transport = FakeTransport();
    final engine = SyncEngine(db, transport);
    await engine.enqueueSessionStart();
    await engine.enqueueSessionEnd();
    await engine.flush();
    expect(transport.delivered.length, 2);
    expect(await db.outboxDao.pendingCount(), 0);
  });

  test('delivers oldest first', () async {
    final transport = FakeTransport();
    final engine = SyncEngine(db, transport);
    await db.outboxDao.enqueue(
      OutboxEventsCompanion.insert(
        eventId: 'later',
        type: 'session_start',
        clientTs: 2000,
        createdAt: 2000,
      ),
    );
    await db.outboxDao.enqueue(
      OutboxEventsCompanion.insert(
        eventId: 'earlier',
        type: 'session_start',
        clientTs: 1000,
        createdAt: 1000,
      ),
    );
    await engine.flush();
    expect(transport.delivered, ['earlier', 'later']);
  });

  test('transient failure keeps the event and stops the pass', () async {
    final transport = FakeTransport();
    final engine = SyncEngine(db, transport);
    // Direct DAO insert: no auto-flush, so the failure is armed first.
    await db.outboxDao.enqueue(
      OutboxEventsCompanion.insert(
        eventId: 'e1',
        type: 'answer',
        clientTs: 1,
        createdAt: 1,
      ),
    );
    transport.failWith['e1'] = Exception('socket closed');

    await engine.flush();
    expect(transport.delivered, isEmpty);
    expect(await db.outboxDao.pendingCount(), 1);

    // Network back: the retry delivers the same event (same id).
    transport.failWith.clear();
    await engine.flush();
    expect(transport.delivered, ['e1']);
    expect(await db.outboxDao.pendingCount(), 0);
  });

  test('permanent failure does not dam the queue behind it', () async {
    final transport = FakeTransport();
    final engine = SyncEngine(db, transport);
    await db.outboxDao.enqueue(
      OutboxEventsCompanion.insert(
        eventId: 'poison',
        type: 'session_start',
        clientTs: 1,
        createdAt: 1,
      ),
    );
    await db.outboxDao.enqueue(
      OutboxEventsCompanion.insert(
        eventId: 'good',
        type: 'session_start',
        clientTs: 2,
        createdAt: 2,
      ),
    );
    transport.failWith['poison'] = PermanentSyncError('42501: rejected');

    await engine.flush();
    expect(transport.delivered, ['good']);
    expect(await db.outboxDao.pendingCount(), 1); // poison still pending
  });

  test('poison event dead-letters after max tries', () async {
    final transport = FakeTransport();
    final engine = SyncEngine(db, transport);
    await db.outboxDao.enqueue(
      OutboxEventsCompanion.insert(
        eventId: 'poison',
        type: 'session_start',
        clientTs: 1,
        createdAt: 1,
      ),
    );
    transport.failWith['poison'] = PermanentSyncError('42501: rejected');

    for (var i = 0; i < OutboxDao.maxTries; i++) {
      await engine.flush();
    }
    expect(await db.outboxDao.pendingCount(), 0);
    expect(await db.outboxDao.deadLetterCount(), 1);

    // Row is kept for diagnosis, with the error recorded.
    final rows = await db.select(db.outboxEvents).get();
    expect(rows.single.lastError, contains('42501'));
    expect(rows.single.tries, OutboxDao.maxTries);
  });

  test('mock_finalize flushes after its attempt answers (FIFO)', () async {
    final transport = FakeTransport();
    final engine = SyncEngine(db, transport);
    await engine.enqueueAnswer(
      questionId: 'q-uuid',
      chosenKey: 'b',
      attemptId: 'attempt-1',
    );
    await engine.enqueueMockFinalize(attemptId: 'attempt-1');
    await engine.flush();

    expect(transport.deliveredEvents.length, 2);
    expect(transport.deliveredEvents.first.type, 'answer');
    expect(transport.deliveredEvents.last.type, 'mock_finalize');
    expect(transport.deliveredEvents.last.attemptId, 'attempt-1');
    expect(await db.outboxDao.pendingCount(), 0);
  });

  // Regression: this used to search `payload` for the attempt id. Answers
  // keep it in the `attemptId` column and have no payload, so it always
  // answered false.
  group('hasPendingForAttempt', () {
    test('finds a queued answer by its attempt column', () async {
      final transport = FakeTransport()..offline = true;
      final engine = SyncEngine(db, transport);
      await engine.enqueueAnswer(
        questionId: 'q-uuid',
        chosenKey: 'b',
        attemptId: 'attempt-1',
      );
      await engine.flush();

      expect(await engine.hasPendingForAttempt('attempt-1'), isTrue);
      expect(await engine.hasPendingForAttempt('attempt-2'), isFalse);
      // The id is matched exactly, not as a substring.
      expect(await engine.hasPendingForAttempt('attempt'), isFalse);
    });

    test('is false once the answer is delivered', () async {
      final transport = FakeTransport()..offline = true;
      final engine = SyncEngine(db, transport);
      await engine.enqueueAnswer(
        questionId: 'q-uuid',
        chosenKey: 'b',
        attemptId: 'attempt-1',
      );
      await engine.flush();
      transport.offline = false;
      await engine.flush();

      expect(await engine.hasPendingForAttempt('attempt-1'), isFalse);
    });

    test('sees an answer queued behind more than one page of older events',
        () async {
      final transport = FakeTransport()..offline = true;
      final engine = SyncEngine(db, transport);
      // pending() returns the oldest 50; put 60 unrelated events ahead.
      for (var i = 0; i < 60; i++) {
        await db.outboxDao.enqueue(
          OutboxEventsCompanion.insert(
            eventId: 'old-$i',
            type: 'session_start',
            clientTs: i,
            createdAt: i,
          ),
        );
      }
      await engine.enqueueAnswer(
        questionId: 'q-uuid',
        chosenKey: 'b',
        attemptId: 'attempt-1',
      );
      await engine.flush();
      expect(
        (await db.outboxDao.pending()).any((e) => e.attemptId == 'attempt-1'),
        isFalse,
        reason: 'the answer is beyond the first page',
      );

      expect(await engine.hasPendingForAttempt('attempt-1'), isTrue);
    });

    test('ignores a dead-lettered event, which will never be delivered',
        () async {
      await db.outboxDao.enqueue(
        OutboxEventsCompanion.insert(
          eventId: 'dead-1',
          type: 'answer',
          attemptId: const Value('attempt-1'),
          clientTs: 1,
          createdAt: 1,
        ),
      );
      for (var i = 0; i < OutboxDao.maxTries; i++) {
        await db.outboxDao.recordFailure('dead-1', 'rejected');
      }
      final engine = SyncEngine(db, FakeTransport());

      expect(await engine.hasPendingForAttempt('attempt-1'), isFalse);
    });
  });

  test('card_state event carries the FSRS snapshot payload', () async {
    final transport = FakeTransport();
    final engine = SyncEngine(db, transport);
    const state = CardMemoryState(
      cardId: 'local-row-id',
      userId: 'local-user',
      difficulty: 5.5,
      stability: 12.25,
      retrievability: 0.93,
      lastReviewedAt: 1721500000,
      nextReviewAt: 1722500000,
      intervalDays: 12,
      lapses: 2,
      reviewCount: 7,
      isNew: false,
      practiceCountSinceReview: 0,
      lastGrade: 2,
    );
    await engine.enqueueCardState(
      cardExternalId: 'potus-47',
      state: state,
    );
    await engine.flush();

    final event = transport.deliveredEvents.single;
    expect(event.type, 'card_state');
    final payload = jsonDecode(event.payload) as Map<String, dynamic>;
    expect(payload['card_id'], 'potus-47');
    expect(payload['stability'], 12.25);
    expect(payload['difficulty'], 5.5);
    expect(payload['reps'], 7);
    expect(payload['lapses'], 2);
    expect(payload['is_new'], false);
    expect(payload['due_at'], isoFromUnixSeconds(1722500000));
    expect(payload['last_reviewed_at'], isoFromUnixSeconds(1721500000));
    expect(await db.outboxDao.pendingCount(), 0);
  });

  test('app_state event carries chapter, xp, and the full deck map', () async {
    final transport = FakeTransport();
    final engine = SyncEngine(db, transport);
    await engine.enqueueAppState(
      chapterNumber: 3,
      dayInChapter: 2,
      xp: 480,
      deckSubscriptions: {'us-executive': true, 'delegation-fl': false},
    );
    await engine.flush();

    final event = transport.deliveredEvents.single;
    expect(event.type, 'app_state');
    final payload = jsonDecode(event.payload) as Map<String, dynamic>;
    expect(payload['chapter_number'], 3);
    expect(payload['day_in_chapter'], 2);
    expect(payload['xp'], 480);
    expect(payload['deck_subscriptions'], {
      'us-executive': true,
      'delegation-fl': false,
    });
  });

  test('signed out: card_state and app_state enqueues are no-ops', () async {
    final engine = SyncEngine(db, FakeTransport(signedIn: false));
    await engine.enqueueAppState(
      chapterNumber: 1,
      dayInChapter: 1,
      xp: 0,
      deckSubscriptions: const {},
    );
    expect(await db.outboxDao.pendingCount(), 0);
  });

  test('answer and review events carry their payload fields', () async {
    final transport = FakeTransport();
    final engine = SyncEngine(db, transport);
    await engine.enqueueAnswer(
      questionId: 'q-uuid',
      chosenKey: 'c',
      attemptId: 'a-uuid',
    );
    await engine.enqueueReview(questionId: 'q2-uuid', grade: 'good');
    // Drain what the fire-and-forget flush inside enqueue may have left.
    await engine.flush();

    expect(transport.deliveredEvents.length, 2);
    final answer =
        transport.deliveredEvents.singleWhere((e) => e.type == 'answer');
    expect(answer.questionId, 'q-uuid');
    expect(answer.chosenKey, 'c');
    expect(answer.attemptId, 'a-uuid');
    final review =
        transport.deliveredEvents.singleWhere((e) => e.type == 'review');
    expect(review.questionId, 'q2-uuid');
    expect(review.grade, 'good');
  });

  group('content reports', () {
    const payload = <String, Object?>{
      'content_type': 'question',
      'content_id': 'q-1',
      'reason': 'wrong_fact',
      'note': null,
      'content_version': 'abc',
      'surface': 'practice',
      'app_version': '1.3.5 (39)',
    };

    test('online: sent straight away, nothing queued', () async {
      final t = FakeTransport();
      final engine = SyncEngine(db, t);
      expect(await engine.reportContent(payload), DeliveryOutcome.sent);
      expect(t.reports, [payload]);
      expect(await db.outboxDao.pendingCount(), 0);
    });

    test('offline: queued, then delivered by the next flush', () async {
      final t = FakeTransport()..offline = true;
      final engine = SyncEngine(db, t);
      expect(await engine.reportContent(payload), DeliveryOutcome.queued);
      expect(await db.outboxDao.pendingCount(), 1);
      final row = (await db.outboxDao.pending()).single;
      expect(row.type, 'content_report');
      expect(jsonDecode(row.payload), payload);

      t.offline = false;
      await engine.flush();
      expect(t.reports, [payload]);
      expect(await db.outboxDao.pendingCount(), 0);
    });

    test('a server refusal is reported, not queued', () async {
      final t = FakeTransport()
        ..reportError = PermanentSyncError('too many reports');
      final engine = SyncEngine(db, t);
      expect(await engine.reportContent(payload), DeliveryOutcome.rejected);
      expect(await db.outboxDao.pendingCount(), 0);
    });

    test('signed out or unconfigured: nothing sent or saved', () async {
      expect(
        await SyncEngine(db, FakeTransport(signedIn: false))
            .reportContent(payload),
        DeliveryOutcome.signedOut,
      );
      expect(
        await SyncEngine(db, null).reportContent(payload),
        DeliveryOutcome.signedOut,
      );
      expect(await db.outboxDao.pendingCount(), 0);
    });
  });
}
