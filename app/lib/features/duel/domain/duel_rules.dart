// lib/features/duel/domain/duel_rules.dart
//
// Every number in a duel, in one place. Pure functions only.

import 'dart:math';

enum DuelSide {
  you,
  quill;

  DuelSide get other => this == you ? quill : you;
}

/// How the question clock works. All three play by the same rules
/// otherwise, and the choice applies to both fighters.
enum DuelPace {
  /// The clock fits the length of the question and speed adds damage.
  standard('Standard', 'Faster answers hit harder'),

  /// Twice the time, and speed does not count.
  steady('Double time', 'Twice the clock, and speed does not count'),

  /// No clock at all.
  untimed('No clock', 'Take as long as you like'),
  ;

  const DuelPace(this.label, this.detail);

  final String label;
  final String detail;

  bool get speedCounts => this == standard;
}

/// How quick a right answer was.
enum DuelGrade {
  snap('Snap point'),
  point('Point'),
  late('Late point');

  const DuelGrade(this.label);

  final String label;
}

abstract final class DuelRules {
  static const roundsToWin = 2;
  static const maxRounds = 3;

  /// Taps this soon after a card or screen appears were meant for whatever
  /// was there before it.
  static const tapGuard = Duration(milliseconds: 300);

  static const fullStanding = 100;

  /// At or below this, hits you take charge your Gavel faster.
  static const rallyStanding = 30;

  static const gavelDamage = 32;
  static const gavelFull = 100;

  /// Level tiebreak cards before the round simply goes to the student.
  /// Only reachable when both fighters keep answering identically.
  static const maxTiebreaks = 6;

  static const quickfireCards = 3;

  /// Damage for a right answer. [used] is the share of the clock it took
  /// (0 to 1); [chain] counts this answer.
  static int damage({
    required double used,
    required int chain,
    required bool quick,
    required DuelPace pace,
  }) {
    final left = (1 - used).clamp(0.0, 1.0);
    final base = quick
        ? (pace.speedCounts ? 8 + (5 * left).round() : 10)
        : (pace.speedCounts ? 16 + (10 * left).round() : 21);
    return base + min(9, 3 * max(0, chain - 1));
  }

  static DuelGrade grade({required double used, required DuelPace pace}) {
    if (!pace.speedCounts) return DuelGrade.point;
    if (used <= 0.40) return DuelGrade.snap;
    if (used <= 0.75) return DuelGrade.point;
    return DuelGrade.late;
  }

  static int gavelForHit(DuelGrade grade) => grade == DuelGrade.snap ? 36 : 28;

  static int gavelForBeingHit(int standingAfter) =>
      standingAfter <= rallyStanding ? 20 : 10;

  /// The standard clock for an exam question: long enough to read it, then
  /// a few seconds to decide.
  static int examSeconds(int charactersToRead) =>
      (4.5 + charactersToRead / 19).round().clamp(10, 20);

  static const faceSeconds = 8;
  static const roleSeconds = 9;
  static const quickSeconds = 6;

  /// The clock a card gets, or null when there is none.
  static Duration? clockFor(int seconds, DuelPace pace) => switch (pace) {
        DuelPace.standard => Duration(seconds: seconds),
        DuelPace.steady => Duration(seconds: seconds * 2),
        DuelPace.untimed => null,
      };
}
