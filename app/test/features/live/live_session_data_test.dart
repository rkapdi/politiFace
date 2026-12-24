import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/live/data/live_session_api.dart';

/// Answers only when told to.
class _SlowApi extends Fake implements LiveSessionApi {
  final waiting = <Completer<LiveQuestionState>>[];

  @override
  Future<LiveQuestionState> question(String sessionId) {
    waiting.add(Completer());
    return waiting.last.future;
  }
}

void main() {
  test('the standings know which row is you', () {
    LiveStanding row(Object? isMe) => LiveStanding.fromJson({
          'rank': 1,
          'handle': 'calm_heron',
          'score': 120,
          'correct_count': 1,
          'is_me': isMe,
        });
    expect(row(true).isMe, isTrue);
    expect(row(false).isMe, isFalse);
    expect(row(null).isMe, isFalse);
  });

  test('a slow server is asked once at a time, and not after closing',
      () async {
    final api = _SlowApi();
    final channel = LiveSessionChannel(api: api, sessionId: 's');
    final seen = <String>[];
    channel.states.listen((s) => seen.add(s.status));

    final first = channel.fetchNow();
    await channel.fetchNow();
    expect(api.waiting, hasLength(1));

    api.waiting.single.complete(const LiveQuestionState(status: 'lobby'));
    await first;
    final second = channel.fetchNow();
    expect(api.waiting, hasLength(2));
    api.waiting.last.complete(const LiveQuestionState(status: 'question'));
    await second;
    await pumpEventQueue();
    expect(seen, ['lobby', 'question']);

    await channel.dispose();
    await channel.fetchNow();
    expect(api.waiting, hasLength(2));
  });
}
