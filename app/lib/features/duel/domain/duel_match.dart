// lib/features/duel/domain/duel_match.dart
//
// The rules of a duel as plain state: no timers, no widgets, no randomness.
// The screen deals a card, collects both answers, and calls [resolve]; what
// happened comes back as an ordered list of beats to animate. Each beat
// carries the numbers as they stand after it, so the screen only ever
// shows what the rules decided.

import 'duel_question.dart';
import 'duel_rules.dart';

/// One fighter's answer. Null in its place means they ran out of time.
class DuelAnswer {
  const DuelAnswer({required this.index, required this.used, this.elapsed});

  final int index;

  /// Share of the clock used, 0 to 1.
  final double used;

  /// Real time taken, for the "fastest point" figure. Null for Quill.
  final Duration? elapsed;
}

/// A fighter's figures that change during a round.
class DuelVitals {
  const DuelVitals({
    required this.standing,
    required this.chain,
    required this.gavel,
  });

  final int standing;
  final int chain;
  final int gavel;
}

sealed class DuelBeat {
  const DuelBeat({required this.side, required this.you, required this.quill});

  /// Who this beat is about: the one who missed, or the one who hit.
  final DuelSide side;
  final DuelVitals you;
  final DuelVitals quill;

  DuelVitals of(DuelSide s) => s == DuelSide.you ? you : quill;
}

enum DuelMissKind { wrong, chainBroken, outOfTime, gavelMissed }

class DuelMiss extends DuelBeat {
  const DuelMiss({
    required super.side,
    required super.you,
    required super.quill,
    required this.kind,
  });

  final DuelMissKind kind;
}

class DuelHit extends DuelBeat {
  const DuelHit({
    required super.side,
    required super.you,
    required super.quill,
    required this.damage,
    required this.grade,
    required this.byGavel,
    required this.floors,
  });

  final int damage;
  final DuelGrade grade;
  final bool byGavel;

  /// This hit took the last of the opponent's Standing.
  final bool floors;
}

enum DuelRoundEnd { floored, time }

class DuelRoundResult {
  const DuelRoundResult({
    required this.winner,
    required this.end,
    required this.yourStanding,
    required this.quillStanding,
  });

  final DuelSide winner;
  final DuelRoundEnd end;
  final int yourStanding;
  final int quillStanding;
}

/// One answered card, for the review afterwards.
class DuelLogEntry {
  const DuelLogEntry({
    required this.question,
    required this.picked,
    required this.byGavel,
  });

  final DuelQuestion question;

  /// Null when the clock ran out.
  final int? picked;
  final bool byGavel;

  bool get correct => picked == question.answerIndex;
}

class DuelStats {
  int answered = 0;
  int correct = 0;
  int bestChain = 0;
  int snaps = 0;
  int gavelsLanded = 0;
  Duration? fastest;
}

class _Fighter {
  int standing = DuelRules.fullStanding;
  int chain = 0;
  int gavel = 0;
  bool armed = false;
  int wins = 0;
  final stats = DuelStats();

  DuelVitals get vitals =>
      DuelVitals(standing: standing, chain: chain, gavel: gavel);
}

class DuelMatch {
  DuelMatch({required this.pace});

  final DuelPace pace;

  final _you = _Fighter();
  final _quill = _Fighter();
  int _round = 0;
  bool _roundOpen = false;

  final List<DuelRoundResult> rounds = [];
  final List<DuelLogEntry> log = [];

  _Fighter _f(DuelSide s) => s == DuelSide.you ? _you : _quill;

  int get round => _round;
  DuelVitals vitals(DuelSide s) => _f(s).vitals;
  DuelStats stats(DuelSide s) => _f(s).stats;
  int wins(DuelSide s) => _f(s).wins;

  bool get isOver => winner != null;
  DuelSide? get winner => _you.wins >= DuelRules.roundsToWin
      ? DuelSide.you
      : _quill.wins >= DuelRules.roundsToWin
          ? DuelSide.quill
          : null;

  /// One more round win ends it for somebody.
  bool get isMatchPoint => !isOver && (_you.wins == 1 || _quill.wins == 1);

  bool get someoneFloored => _you.standing <= 0 || _quill.standing <= 0;
  bool get isLevel => _you.standing == _quill.standing;

  void beginRound() {
    assert(!_roundOpen && !isOver, 'a round is already open or the match over');
    _round++;
    _roundOpen = true;
    for (final f in [_you, _quill]) {
      f
        ..standing = DuelRules.fullStanding
        ..chain = 0;
    }
    // The Gavel (and an armed one) carries over from round to round.
  }

  // ---- The Gavel ----

  bool gavelReady(DuelSide s) =>
      _f(s).gavel >= DuelRules.gavelFull && !_f(s).armed;
  bool gavelArmed(DuelSide s) => _f(s).armed;

  /// Arms a full Gavel. It drops once the card in play is settled.
  bool armGavel(DuelSide s) {
    if (!gavelReady(s)) return false;
    _f(s).armed = true;
    return true;
  }

  /// Spends an armed Gavel. The meter is gone whether the question that
  /// follows is answered or missed.
  void dropGavel(DuelSide s) {
    assert(_f(s).armed, 'only an armed Gavel can drop');
    _f(s)
      ..armed = false
      ..gavel = 0;
  }

  // ---- Settling a card ----

  /// Settles a card both fighters saw.
  List<DuelBeat> resolve(
    DuelQuestion q, {
    required DuelAnswer? you,
    required DuelAnswer? quill,
  }) {
    _record(q, you, byGavel: false);
    final answers = {DuelSide.you: you, DuelSide.quill: quill};
    final beats = <DuelBeat>[];
    final hitters = <DuelSide>[];

    for (final side in DuelSide.values) {
      final a = answers[side];
      final f = _f(side);
      f.stats.answered++;
      if (a != null && a.index == q.answerIndex) {
        f.chain++;
        f.stats.correct++;
        if (f.chain > f.stats.bestChain) f.stats.bestChain = f.chain;
        final took = a.elapsed;
        final best = f.stats.fastest;
        if (took != null && (best == null || took < best)) {
          f.stats.fastest = took;
        }
        hitters.add(side);
      } else {
        final had = f.chain;
        f.chain = 0;
        beats.add(
          DuelMiss(
            side: side,
            you: _you.vitals,
            quill: _quill.vitals,
            kind: a == null
                ? DuelMissKind.outOfTime
                : had >= 2
                    ? DuelMissKind.chainBroken
                    : DuelMissKind.wrong,
          ),
        );
      }
    }

    // The faster right answer lands first, and a floored fighter never
    // gets theirs in. A dead heat goes to the student, and so does every
    // card when speed does not count: nobody is floored there for being slow.
    if (pace.speedCounts &&
        hitters.length == 2 &&
        answers[DuelSide.quill]!.used < answers[DuelSide.you]!.used) {
      hitters.setAll(0, [DuelSide.quill, DuelSide.you]);
    }
    for (final side in hitters) {
      final used = answers[side]!.used;
      final attacker = _f(side);
      final target = _f(side.other);
      final grade = DuelRules.grade(used: used, pace: pace);
      final damage = DuelRules.damage(
        used: used,
        chain: attacker.chain,
        quick: q.isQuick,
        pace: pace,
      );
      if (grade == DuelGrade.snap) attacker.stats.snaps++;
      _hurt(target, damage);
      _charge(attacker, DuelRules.gavelForHit(grade));
      _charge(target, DuelRules.gavelForBeingHit(target.standing));
      beats.add(_hit(side, damage, grade, byGavel: false));
      if (target.standing <= 0) break;
    }
    return beats;
  }

  /// Settles a Gavel question, which only [side] answers. It never touches
  /// the Chain, and being hit by it charges nothing.
  DuelBeat resolveGavel(
    DuelQuestion q, {
    required DuelSide side,
    required DuelAnswer? answer,
  }) {
    if (side == DuelSide.you) _record(q, answer, byGavel: true);
    final f = _f(side);
    f.stats.answered++;
    if (answer == null || answer.index != q.answerIndex) {
      return DuelMiss(
        side: side,
        you: _you.vitals,
        quill: _quill.vitals,
        kind: DuelMissKind.gavelMissed,
      );
    }
    f.stats
      ..correct += 1
      ..gavelsLanded += 1;
    _hurt(_f(side.other), DuelRules.gavelDamage);
    return _hit(side, DuelRules.gavelDamage, DuelGrade.point, byGavel: true);
  }

  DuelHit _hit(
    DuelSide side,
    int damage,
    DuelGrade grade, {
    required bool byGavel,
  }) =>
      DuelHit(
        side: side,
        you: _you.vitals,
        quill: _quill.vitals,
        damage: damage,
        grade: grade,
        byGavel: byGavel,
        floors: _f(side.other).standing <= 0,
      );

  void _hurt(_Fighter f, int damage) =>
      f.standing = (f.standing - damage).clamp(0, DuelRules.fullStanding);

  void _charge(_Fighter f, int by) =>
      f.gavel = (f.gavel + by).clamp(0, DuelRules.gavelFull);

  void _record(DuelQuestion q, DuelAnswer? a, {required bool byGavel}) =>
      log.add(DuelLogEntry(question: q, picked: a?.index, byGavel: byGavel));

  // ---- Ending a round ----

  /// Closes the round on the current Standing. Still level (only possible
  /// after [DuelRules.maxTiebreaks] level tiebreaks), it goes to the
  /// student.
  DuelRoundResult endRound() {
    assert(_roundOpen, 'no round is open');
    _roundOpen = false;
    final winner =
        _you.standing >= _quill.standing ? DuelSide.you : DuelSide.quill;
    _f(winner).wins++;
    final result = DuelRoundResult(
      winner: winner,
      end: someoneFloored ? DuelRoundEnd.floored : DuelRoundEnd.time,
      yourStanding: _you.standing,
      quillStanding: _quill.standing,
    );
    rounds.add(result);
    return result;
  }
}
