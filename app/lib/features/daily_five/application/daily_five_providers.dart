// lib/features/daily_five/application/daily_five_providers.dart
//
// Today's 5 in the app: where it comes from, which bundled questions it
// maps to, and the answers given so far.
//
// Today's 5 needs the server (it is the same five for everyone, graded
// there) and an account. Without either, [dailyFiveProvider] is null and
// the Today screen simply does not offer it.
//
// "One try" has to survive the app being closed half-way: every answer is
// saved the moment it is given ([DailyFiveProgressStore]), and reopening
// resumes at the next unanswered question. An answer, once saved, is never
// replaced.

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../../app/providers.dart';
import '../../../core/database/daos/meta_dao.dart';
import '../../fcle/application/fcle_providers.dart';
import '../../fcle/domain/fcle_question.dart';
import '../../fcle/domain/server_ids.dart';
import '../../leaderboard/application/leaderboard_providers.dart';
import '../data/daily_five_api.dart';

/// Today's five with the bundled questions they map to.
class DailyFive {
  const DailyFive({required this.state, required this.questions});

  final DailyFiveState state;

  /// The five questions, in the order to show them.
  final List<FcleQuestion> questions;
}

/// The bundled questions for the server's ids, in the server's order. Null
/// when this build does not carry one of them (an older app on a day the
/// bank has moved on): the five cannot be shown fairly, so they are not
/// shown at all.
List<FcleQuestion>? resolveDailyFive(
  List<String> serverIds,
  Iterable<FcleQuestion> bank,
) {
  final byServerId = {
    for (final q in bank) serverUuidForQuestion(q.id): q,
  };
  final out = <FcleQuestion>[];
  for (final id in serverIds) {
    final q = byServerId[id];
    if (q == null) return null;
    out.add(q);
  }
  return out;
}

/// Null without a backend or a signed-in account. A provider so a test can
/// stand in for the network.
final dailyFiveApiProvider = Provider<DailyFiveApi?>((ref) {
  if (!ref.watch(syncEngineProvider).isActive) return null;
  return SupabaseDailyFiveApi(Supabase.instance.client);
});

/// Today's five, or null when it is not available right now (no account,
/// offline, a server without it yet, or a question this build lacks).
final dailyFiveProvider = FutureProvider.autoDispose<DailyFive?>((ref) async {
  final api = ref.watch(dailyFiveApiProvider);
  if (api == null) return null;
  try {
    final cohortId = await ref.watch(selectedCohortIdProvider.future);
    final state = await api.fetch(cohortId: cohortId);
    final bank = await ref.watch(questionBankProvider.future);
    final questions = resolveDailyFive(state.questionIds, bank.all);
    if (questions == null) return null;
    return DailyFive(state: state, questions: questions);
  } catch (_) {
    return null;
  }
});

/// The answers given so far for one day's five.
class DailyFiveProgress {
  const DailyFiveProgress({
    required this.day,
    this.answers = const {},
    this.seconds = 0,
  });

  final String day;

  /// Server question id to the chosen option key.
  final Map<String, String> answers;

  /// Time spent on the questions so far.
  final int seconds;

  /// Adds an answer. An earlier answer to the same question is kept: one
  /// try means the first choice stands.
  DailyFiveProgress answered(String questionId, String key, int seconds) =>
      DailyFiveProgress(
        day: day,
        answers: {questionId: key, ...answers},
        seconds: seconds > this.seconds ? seconds : this.seconds,
      );

  String encode() =>
      jsonEncode({'day': day, 'answers': answers, 'seconds': seconds});

  /// Null when [raw] is missing, unreadable, or for another day.
  static DailyFiveProgress? decode(String? raw, String day) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      if (map['day'] != day) return null;
      return DailyFiveProgress(
        day: day,
        answers: {
          for (final e in (map['answers'] as Map<String, dynamic>).entries)
            if (e.value is String) e.key: e.value as String,
        },
        seconds: (map['seconds'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

class DailyFiveProgressStore {
  DailyFiveProgressStore(this._meta);

  final MetaDao _meta;

  static const metaKey = 'daily5.progress';

  /// What has been answered for [day]; empty when nothing has, or when
  /// what is stored belongs to an earlier day.
  Future<DailyFiveProgress> load(String day) async =>
      DailyFiveProgress.decode(await _meta.get(metaKey), day) ??
      DailyFiveProgress(day: day);

  Future<void> save(DailyFiveProgress progress) =>
      _meta.set(metaKey, progress.encode());
}

final dailyFiveProgressStoreProvider = Provider<DailyFiveProgressStore>(
  (ref) => DailyFiveProgressStore(ref.watch(databaseProvider).metaDao),
);

/// How many of today's five have been answered on this phone but not yet
/// sent. Zero when Today's 5 is unavailable or already played.
final dailyFiveAnsweredProvider = FutureProvider.autoDispose<int>((ref) async {
  final five = await ref.watch(dailyFiveProvider.future);
  if (five == null || five.state.played) return 0;
  final progress =
      await ref.watch(dailyFiveProgressStoreProvider).load(five.state.day);
  return progress.answers.length;
});

/// What the Today card says about today's five before it has been played.
class DailyFiveCardCopy {
  const DailyFiveCardCopy({
    required this.closes,
    required this.detail,
    required this.action,
  });

  /// "Closes in 5h 12m".
  final String closes;
  final String detail;
  final String action;

  factory DailyFiveCardCopy.of(
    DailyFiveState state, {
    required int answered,
    required DateTime now,
  }) {
    final c = state.classInfo;
    final String detail;
    if (answered > 0) {
      detail = 'You have answered $answered of 5. Those answers are kept; '
          'finish the rest before it closes.';
    } else if (c != null && c.members > 1) {
      detail = 'Everyone gets the same five. ${c.played} of ${c.members} '
          'classmates have played.';
    } else if (state.everyonePlayed > 0) {
      detail = 'Everyone gets the same five. '
          '${state.everyonePlayed == 1 ? '1 person has' : '${state.everyonePlayed} people have'} '
          'played today.';
    } else {
      detail = 'Everyone gets the same five. Be the first to play today.';
    }
    return DailyFiveCardCopy(
      closes: 'Closes in ${closesInLabel(state.closesAt, now)}',
      detail: detail,
      action: answered > 0 ? "Finish today's 5" : "Play today's 5",
    );
  }
}

/// The one line that sums up a played five on the Today screen.
String dailyFiveSummaryLine(DailyFiveState s) {
  final c = s.classInfo;
  final rank = c?.rank;
  if (c != null && rank != null && c.played > 1) {
    return '${ordinal(rank)} of ${c.played} in your class so far';
  }
  final beat = s.beatPercent;
  if (beat != null) {
    return s.campus
        ? 'You beat $beat% of your campus'
        : 'You beat $beat% of everyone who played';
  }
  return 'See how you did';
}

/// "5h 12m", "48m", "under a minute": how long until [closesAt].
String closesInLabel(DateTime closesAt, DateTime now) {
  final left = closesAt.difference(now);
  if (left.inMinutes < 1) return 'under a minute';
  if (left.inHours < 1) return '${left.inMinutes}m';
  final minutes = left.inMinutes - left.inHours * 60;
  return minutes == 0 ? '${left.inHours}h' : '${left.inHours}h ${minutes}m';
}

/// "1st", "2nd", "3rd", "4th", "11th", "22nd".
String ordinal(int n) {
  final tens = n % 100;
  if (tens >= 11 && tens <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

/// "0:55", "1:10": minutes and seconds.
String clockLabel(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
