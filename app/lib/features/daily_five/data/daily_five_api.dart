// lib/features/daily_five/data/daily_five_api.dart
//
// Today's 5 over the wire: the same five exam questions for everyone, one
// try a day (supabase/migrations/20261116000300_daily_five.sql).
//
// The server picks the five and grades the attempt. The app shows the
// questions from its bundled bank (matched by the server's question id)
// and tells the server only which option was chosen.

import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

class DailyFiveAnswer {
  const DailyFiveAnswer({
    required this.questionId,
    required this.chosenKey,
    required this.correct,
  });

  /// The server's question id.
  final String questionId;
  final String chosenKey;
  final bool correct;
}

class DailyFiveResult {
  const DailyFiveResult({
    required this.score,
    required this.seconds,
    required this.answers,
  });

  final int score;
  final int seconds;

  /// In the order the questions were shown.
  final List<DailyFiveAnswer> answers;
}

class DailyFiveStanding {
  const DailyFiveStanding({
    required this.handle,
    required this.avatarId,
    required this.score,
    required this.seconds,
    required this.you,
  });

  final String handle;
  final int avatarId;
  final int score;
  final int seconds;
  final bool you;
}

class DailyFiveClass {
  const DailyFiveClass({
    required this.cohortId,
    required this.name,
    required this.members,
    required this.played,
    required this.top,
    this.rank,
  });

  final String cohortId;
  final String name;

  /// Students in the class, and how many of them have played today.
  final int members;
  final int played;

  /// The viewer's place among classmates who have played; null until they
  /// have.
  final int? rank;

  /// The best three so far.
  final List<DailyFiveStanding> top;
}

class DailyFiveState {
  const DailyFiveState({
    required this.day,
    required this.closesAt,
    required this.questionIds,
    required this.everyonePlayed,
    this.me,
    this.classInfo,
    this.campus = false,
    this.beatPercent,
  });

  /// yyyy-mm-dd, the day this set belongs to (it runs noon to noon,
  /// Eastern time).
  final String day;

  /// When this set closes and the next five arrive.
  final DateTime closesAt;

  /// The five, as server question ids, in the order to show them.
  final List<String> questionIds;

  /// The viewer's attempt, once they have played.
  final DailyFiveResult? me;
  final DailyFiveClass? classInfo;

  /// How many people anywhere have played today.
  final int everyonePlayed;

  /// Whether [beatPercent] counts the viewer's own school only.
  final bool campus;

  /// The share of other players the viewer did better than. Null until
  /// they have played and enough others have.
  final int? beatPercent;

  bool get played => me != null;
}

/// Parses what `daily_five` and `submit_daily_five` return. Pure, so the
/// shape contract with the server is unit-testable. Throws
/// [FormatException] on anything that is not a usable state.
DailyFiveState parseDailyFive(Object? raw) {
  if (raw is! Map) throw const FormatException('daily five: not an object');
  final ids = [
    for (final id in raw['question_ids'] as List? ?? const [])
      if (id is String) id,
  ];
  final closes = DateTime.tryParse(raw['closes_at'] as String? ?? '');
  final day = raw['day'] as String? ?? '';
  if (ids.length != 5 || closes == null || day.isEmpty) {
    throw const FormatException('daily five: incomplete');
  }

  DailyFiveResult? me;
  final m = raw['me'];
  if (m is Map) {
    me = DailyFiveResult(
      score: (m['score'] as num?)?.toInt() ?? 0,
      seconds: (m['seconds'] as num?)?.toInt() ?? 0,
      answers: [
        for (final a in m['answers'] as List? ?? const [])
          if (a is Map)
            DailyFiveAnswer(
              questionId: a['question_id'] as String? ?? '',
              chosenKey: a['chosen_key'] as String? ?? '',
              correct: a['correct'] == true,
            ),
      ],
    );
  }

  DailyFiveClass? classInfo;
  final c = raw['class'];
  if (c is Map) {
    classInfo = DailyFiveClass(
      cohortId: c['cohort_id'] as String? ?? '',
      name: c['name'] as String? ?? '',
      members: (c['members'] as num?)?.toInt() ?? 0,
      played: (c['played'] as num?)?.toInt() ?? 0,
      rank: (c['rank'] as num?)?.toInt(),
      top: [
        for (final t in c['top'] as List? ?? const [])
          if (t is Map)
            DailyFiveStanding(
              handle: t['handle'] as String? ?? '',
              avatarId: (t['avatar_id'] as num?)?.toInt() ?? 0,
              score: (t['score'] as num?)?.toInt() ?? 0,
              seconds: (t['seconds'] as num?)?.toInt() ?? 0,
              you: t['you'] == true,
            ),
      ],
    );
  }

  final e = raw['everyone'];
  final everyone = e is Map ? e : const <String, dynamic>{};
  return DailyFiveState(
    day: day,
    closesAt: closes.toUtc(),
    questionIds: ids,
    me: me,
    classInfo: classInfo,
    everyonePlayed: (everyone['played'] as num?)?.toInt() ?? 0,
    campus: everyone['scope'] == 'campus',
    beatPercent: (everyone['beat_percent'] as num?)?.toInt(),
  );
}

abstract class DailyFiveApi {
  /// Today's five and how everyone is doing.
  Future<DailyFiveState> fetch({String? cohortId});

  /// The one try. [answers] maps each server question id to the chosen
  /// option key. Safe to repeat: the first result stands.
  Future<DailyFiveState> submit({
    required String day,
    required Map<String, String> answers,
    required int seconds,
    String? cohortId,
  });
}

class SupabaseDailyFiveApi implements DailyFiveApi {
  SupabaseDailyFiveApi(this._client);

  final SupabaseClient _client;

  @override
  Future<DailyFiveState> fetch({String? cohortId}) async => parseDailyFive(
        await _client.rpc<dynamic>(
          'daily_five',
          params: {'p_cohort': cohortId},
        ),
      );

  @override
  Future<DailyFiveState> submit({
    required String day,
    required Map<String, String> answers,
    required int seconds,
    String? cohortId,
  }) async =>
      parseDailyFive(
        await _client.rpc<dynamic>(
          'submit_daily_five',
          params: {
            'p_answers': [
              for (final e in answers.entries)
                {'question_id': e.key, 'chosen_key': e.value},
            ],
            'p_seconds': seconds,
            'p_day': day,
            'p_cohort': cohortId,
          },
        ),
      );
}
