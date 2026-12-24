// Every kind of event the phone saves must really reach the server, with
// what the student did in it. Uses the real Supabase client.

import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/sync/auth_service.dart';
import 'package:politiface/core/sync/sync_engine.dart';

import 'fake_supabase.dart';

OutboxEvent _event(String type, {String payload = '{}'}) => OutboxEvent(
      eventId: 'event-1',
      type: type,
      payload: payload,
      questionId: 'question-1',
      chosenKey: 'b',
      grade: 'good',
      attemptId: 'attempt-1',
      clientTs: 0,
      createdAt: 0,
      tries: 0,
    );

void main() {
  late FakeSupabase server;
  late SupabaseTransport transport;
  setUp(() async {
    server = FakeSupabase();
    transport = SupabaseTransport(server.client);
    expect(transport.isSignedIn, isFalse);
    await AuthService(server.client)
        .verifyOtp(email: 'ana@example.test', code: '123456');
    expect(transport.isSignedIn, isTrue);
  });
  tearDown(() => server.client.dispose());

  Matcher has(Map<String, Object?> fields) =>
      allOf([for (final f in fields.entries) containsPair(f.key, f.value)]);

  test('an answer', () async {
    await transport.sendAnswer(_event('answer'));
    expect(
      server.sentBodies['POST /rest/v1/rpc/submit_answer'],
      has({
        'p_event_id': 'event-1',
        'p_question_id': 'question-1',
        'p_chosen_key': 'b',
        'p_attempt_id': 'attempt-1',
      }),
    );
  });

  test('a review', () async {
    await transport.sendReview(_event('review'));
    expect(
      server.sentBodies['POST /rest/v1/rpc/submit_review'],
      has({
        'p_event_id': 'event-1',
        'p_question_id': 'question-1',
        'p_grade': 'good',
      }),
    );
  });

  test('a finished mock', () async {
    await transport.sendMockFinalize(_event('mock_finalize'));
    expect(
      server.sentBodies['POST /rest/v1/rpc/finalize_mock'],
      {'p_attempt_id': 'attempt-1'},
    );
  });

  test('the start of a session', () async {
    await transport.sendSessionEvent(_event('session_start'));
    expect(
      server.sentBodies['POST /rest/v1/events'],
      has({
        'event_id': 'event-1',
        'user_id': fakeUserId,
        'type': 'session_start',
      }),
    );
  });

  test("a card's progress", () async {
    await transport.upsertCardState(
      _event('card_state', payload: '{"card_id":"c1","stability":4.5}'),
    );
    expect(
      server.sentBodies['POST /rest/v1/card_states'],
      has({'user_id': fakeUserId, 'card_id': 'c1', 'stability': 4.5}),
    );
  });

  test("the student's place, points and decks", () async {
    await transport.upsertAppState(
      _event('app_state', payload: '{"chapter_number":2,"xp":120}'),
    );
    expect(
      server.sentBodies['POST /rest/v1/user_app_state'],
      has({'user_id': fakeUserId, 'chapter_number': 2, 'xp': 120}),
    );
  });
}
