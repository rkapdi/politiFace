// lib/features/duel/domain/quill.dart
//
// Quill, the practice bot. It plays a little below the student's own recent
// level, eases off when it is ahead and pushes when it is behind, and a
// slow correction steers the long run toward the student winning a bit more
// than half the time. It is always labelled a bot.

import 'dart:math';

import 'duel_question.dart';
import 'duel_rules.dart';

/// What Quill remembers about the student, kept on the device only.
class QuillProfile {
  const QuillProfile({this.accuracy = 0.7, this.pace = 0.45, this.edge = 0});

  /// Moving average of how often the student is right.
  final double accuracy;

  /// Moving average of the share of the clock they use.
  final double pace;

  /// The slow correction: positive makes Quill tougher.
  final double edge;

  static const _weight = 0.15;
  static const _targetWinRate = 0.55;

  /// After the student answers. [used] is null when the clock ran out or
  /// there was no clock to measure against.
  QuillProfile afterAnswer({required bool correct, double? used}) =>
      QuillProfile(
        accuracy: accuracy * (1 - _weight) + (correct ? _weight : 0),
        pace: used == null
            ? pace
            : pace * (1 - _weight) + used.clamp(0.0, 1.0) * _weight,
        edge: edge,
      );

  QuillProfile afterMatch({required bool studentWon}) => QuillProfile(
        accuracy: accuracy,
        pace: pace,
        edge: (edge + 0.05 * ((studentWon ? 1 : 0) - _targetWinRate))
            .clamp(-0.20, 0.30),
      );
}

/// What Quill will do with one card.
class QuillPlan {
  const QuillPlan({required this.index, required this.used});

  final int index;

  /// Share of the clock it takes, 0 to 1.
  final double used;
}

class Quill {
  Quill(this._random);

  final Random _random;

  QuillPlan plan(
    DuelQuestion q, {
    required QuillProfile profile,
    required int yourStanding,
    required int quillStanding,
    required int yourWins,
    required int quillWins,
    bool gavel = false,
  }) {
    final lead = ((quillStanding - yourStanding) / DuelRules.fullStanding +
            0.5 * (quillWins - yourWins))
        .clamp(-1.0, 1.0);
    var chance = (profile.accuracy -
            0.03 +
            profile.edge -
            (lead > 0 ? 0.24 * lead : 0.10 * lead))
        .clamp(0.30, 0.97);
    if (gavel || q.difficulty >= 4) chance -= 0.15;
    if (q.format != DuelFormat.exam) chance += 0.06;

    final used = (profile.pace *
            (0.97 - 0.6 * profile.edge + 0.30 * lead) *
            (0.75 + 0.5 * _random.nextDouble()))
        .clamp(0.12, 0.92);

    if (_random.nextDouble() < chance) {
      return QuillPlan(index: q.answerIndex, used: used);
    }
    var wrong = _random.nextInt(q.options.length - 1);
    if (wrong >= q.answerIndex) wrong++;
    return QuillPlan(index: wrong, used: used);
  }
}
