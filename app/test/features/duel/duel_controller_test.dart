// Whole duels in fake time, through the real controller, rules and Quill.

import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/feedback/pf_feedback.dart';
import 'package:politiface/features/duel/application/duel_controller.dart';
import 'package:politiface/features/duel/domain/duel_dealer.dart';
import 'package:politiface/features/duel/domain/duel_question.dart';
import 'package:politiface/features/duel/domain/duel_rules.dart';
import 'package:politiface/features/duel/domain/quill.dart';

import 'duel_fixtures.dart';

/// Plays one duel to the end as a student who is right [accuracy] of the
/// time and takes about [speed] of the clock.
class Player {
  Player({
    required this.accuracy,
    this.speed = 0.4,
    int seed = 1,
    this.pace = DuelPace.standard,
    QuillProfile profile = const QuillProfile(),
    DuelPool? from,
    this.useGavel = true,
    Future<bool> Function(DuelQuestion card)? prepare,
  }) : random = Random(seed) {
    duel = DuelController(
      dealer: DuelDealer(pool: from ?? pool(), random: Random(seed + 7919)),
      pace: pace,
      profile: profile,
      random: Random(seed + 104729),
      play: played.add,
      announce: said.add,
      onFinished: (_) => finished++,
      clock: () => start.add(async.elapsed),
      prepare: prepare,
    );
    duel.addListener(_react);
  }

  final double accuracy;
  final double speed;
  final DuelPace pace;
  final bool useGavel;
  final Random random;
  final async = FakeAsync();
  final start = DateTime(2026, 12, 19);
  late final DuelController duel;
  final played = <PfMoment>[];
  final said = <String>[];
  int finished = 0;
  Object? _answered;

  /// Null accuracy draws never answer.
  bool silent = false;

  void _react() {
    expect(duel.you.standing, inInclusiveRange(0, 100));
    expect(duel.quill.standing, inInclusiveRange(0, 100));
    if (duel.waitingForNext) {
      Future<void>.delayed(const Duration(milliseconds: 300), duel.next);
    }
    if (useGavel && duel.canDropGavel) duel.dropGavel();
    final card = duel.card;
    if (!duel.canAnswer || silent || identical(_answered, card)) return;
    _answered = card;
    final right = random.nextDouble() < accuracy;
    final index = right
        ? card!.answerIndex
        : (card!.answerIndex + 1) % card.options.length;
    final share = (speed * (0.6 + 0.8 * random.nextDouble())).clamp(0.05, 1.2);
    Future<void>.delayed(
      Duration(seconds: card.seconds) * share,
      () => duel.answer(index),
    );
  }

  /// Runs to the end. Fails if the duel gets stuck.
  void finish() {
    async.run((_) => duel.start());
    var minutes = 0;
    while (duel.phase != DuelPhase.finished && minutes++ < 30) {
      async.elapse(const Duration(minutes: 1));
    }
    expect(duel.phase, DuelPhase.finished, reason: 'the duel got stuck');
  }
}

void main() {
  test('every pace plays to a result, whoever is playing', () {
    for (final pace in DuelPace.values) {
      for (final accuracy in [0.0, 0.5, 1.0]) {
        for (var seed = 0; seed < 6; seed++) {
          final p = Player(accuracy: accuracy, seed: seed, pace: pace)
            ..finish();
          expect(p.finished, 1, reason: 'the result is reported once');
          expect(p.duel.match.winner, isNotNull);
          expect(p.duel.match.rounds.length, inInclusiveRange(2, 3));
          expect(p.async.pendingTimers, isEmpty);
        }
      }
    }
  });

  test('a fast student does not make Quill hit harder', () {
    // The same first card and the same Quill, met fast and met late. Only
    // the first: after that Quill adapts to how the student plays.
    (int, int) firstCard(int seed, double speed) {
      final p = Player(accuracy: 0, speed: speed, seed: seed);
      p.async.run((_) => p.duel.start());
      while (p.duel.match.log.isEmpty) {
        p.async.elapse(const Duration(milliseconds: 100));
      }
      final met = p.duel.match;
      p.duel.dispose();
      return (
        met.vitals(DuelSide.you).standing,
        met.vitals(DuelSide.quill).gavel,
      );
    }

    var hits = 0;
    for (var seed = 0; seed < 60; seed++) {
      final fast = firstCard(seed, 0.08);
      expect(fast, firstCard(seed, 1), reason: 'seed $seed');
      if (fast.$1 < 100) hits++;
    }
    expect(hits, greaterThan(20));
  });

  test('once the duel is decided it cannot be paused', () {
    final p = Player(accuracy: 1);
    p.async.run((_) => p.duel.start());
    while (!p.duel.match.isOver) {
      p.async.elapse(const Duration(milliseconds: 100));
    }
    expect(p.duel.phase, DuelPhase.roundOver);
    p.duel.pause();
    expect(p.duel.isPaused, isFalse);
    p.async.elapse(const Duration(seconds: 3));
    expect(p.duel.phase, DuelPhase.finished);
  });

  test('the Gavel is announced with the answer, not over it', () {
    final p = Player(accuracy: 1, useGavel: false)..finish();
    final gavel = p.said.where((m) => m.contains('Your Gavel is ready.'));
    expect(gavel, isNotEmpty);
    expect(gavel, everyElement(startsWith('Correct.')));
  });

  test('quill is a fair fight at every level', () {
    final report = <String>[];
    for (final (accuracy, speed) in [(0.5, 0.6), (0.7, 0.45), (0.9, 0.3)]) {
      var wins = 0;
      var games = 0;
      var seconds = 0;
      for (var student = 0; student < 12; student++) {
        var profile = const QuillProfile();
        for (var game = 0; game < 20; game++) {
          final p = Player(
            accuracy: accuracy,
            speed: speed,
            seed: student * 1000 + game,
            profile: profile,
          )..finish();
          final won = p.duel.match.winner == DuelSide.you;
          profile = p.duel.profile.afterMatch(studentWon: won);
          games++;
          if (won) wins++;
          seconds += p.async.elapsed.inSeconds;
        }
      }
      final rate = wins / games;
      report.add('${(accuracy * 100).round()}% right: wins '
          '${(rate * 100).round()}%, ~${seconds ~/ games}s max');
      expect(rate, inInclusiveRange(0.42, 0.72), reason: report.last);
    }
    printOnFailure(report.join('\n'));
    // ignore: avoid_print
    print(report.join('\n'));
  });

  test('a card whose portrait will not load is swapped for one in words', () {
    var refused = 0;
    final shown = <DuelQuestion>[];
    final p = Player(
      accuracy: 0.7,
      prepare: (card) async {
        final portrait =
            card.photo != null || (card.optionPhotos?.isNotEmpty ?? false);
        if (portrait) refused++;
        return !portrait;
      },
    );
    p.duel.addListener(() {
      final card = p.duel.card;
      if (p.duel.canAnswer && card != null && !shown.contains(card)) {
        shown.add(card);
      }
    });
    p.finish();
    expect(refused, greaterThan(0), reason: 'the pool deals portraits');
    expect(
      shown.where((c) => c.photo != null || (c.optionPhotos ?? []).isNotEmpty),
      isEmpty,
    );
  });
}
