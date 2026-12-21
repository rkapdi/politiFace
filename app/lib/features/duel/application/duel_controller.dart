// lib/features/duel/application/duel_controller.dart
//
// Runs one duel against Quill from "I am ready" to the last hit: deals the
// cards, runs the clock, plays Quill, and paces what the rules decided so
// it can be seen. The screen listens and draws; it decides nothing.

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../core/feedback/pf_feedback.dart';
import '../domain/duel_dealer.dart';
import '../domain/duel_match.dart';
import '../domain/duel_question.dart';
import '../domain/duel_rules.dart';
import '../domain/quill.dart';
import 'duel_timeline.dart';

enum DuelPhase {
  /// The versus screen, waiting for "I am ready".
  ready,
  roundIntro,
  question,
  reveal,
  gavelIntro,
  roundOver,
  finished,
}

/// What the card on screen is for.
enum DuelCardKind { standard, quickfire, tiebreak, gavel }

class DuelController extends ChangeNotifier {
  DuelController({
    required DuelDealer dealer,
    required DuelPace pace,
    required QuillProfile profile,
    required Random random,
    required this.play,
    required this.announce,
    required this.onFinished,
    this.prepare,
    DateTime Function()? clock,
  })  : _dealer = dealer,
        _profile = profile,
        _random = random,
        _quillBot = Quill(random),
        match = DuelMatch(pace: pace),
        _timeline = DuelTimeline(clock: clock);

  final DuelDealer _dealer;
  final Random _random;
  final Quill _quillBot;
  final DuelTimeline _timeline;
  final DuelMatch match;

  /// Plays a moment's sound and haptic.
  final void Function(PfMoment moment) play;

  /// Says something to a screen reader.
  final void Function(String message) announce;

  /// Called once, as soon as the duel is decided (before the last
  /// animation), so leaving early cannot lose the result.
  final void Function(DuelController duel) onFinished;

  /// Gets a card's portraits ready before its clock starts. Returns false
  /// when a portrait could not be shown; the card is then swapped for one
  /// in words, so nobody is timed on a question they cannot see.
  final Future<bool> Function(DuelQuestion card)? prepare;

  DuelPace get pace => match.pace;

  QuillProfile _profile;
  QuillProfile get profile => _profile;
  List<String> get dealt => _dealer.dealt;

  // ---- What is on screen ----

  DuelPhase phase = DuelPhase.ready;
  DuelQuestion? card;
  DuelCardKind kind = DuelCardKind.standard;

  /// "Question 2 of 5", "Quickfire 1 of 3", "Tiebreak".
  String label = '';

  /// Whose Gavel question this is; null when both answer.
  DuelSide? solo;

  int? yourPick;
  int? quillPick;
  bool quillLocked = false;

  /// The bars as drawn, which trail the rules by one animation.
  DuelVitals you = const DuelVitals(
    standing: DuelRules.fullStanding,
    chain: 0,
    gavel: 0,
  );
  DuelVitals quill = const DuelVitals(
    standing: DuelRules.fullStanding,
    chain: 0,
    gavel: 0,
  );

  /// The hit or miss being shown. [beatNumber] changes with every beat, so
  /// two equal beats in a row still animate twice.
  DuelBeat? beat;
  int beatNumber = 0;

  DuelRoundResult? roundResult;

  /// With no clock, the fight waits for a tap after each answer.
  bool waitingForNext = false;

  bool get isPaused => _timeline.isPaused;

  bool get canAnswer =>
      phase == DuelPhase.question &&
      solo != DuelSide.quill &&
      !isPaused &&
      _pick != null &&
      !_pick!.isCompleted;

  bool get canDropGavel =>
      (phase == DuelPhase.question || phase == DuelPhase.reveal) &&
      (kind == DuelCardKind.standard || kind == DuelCardKind.quickfire) &&
      !isPaused &&
      !match.someoneFloored &&
      match.gavelReady(DuelSide.you);

  /// The whole clock for this card, or null when there is none.
  Duration? clock;
  Duration _shownAt = Duration.zero;
  Duration? _stoppedAt;

  /// What is left on the clock. Reads the time, so call it every frame.
  Duration? get clockLeft {
    final total = clock;
    if (total == null) return null;
    final used = (_stoppedAt ?? _timeline.now) - _shownAt;
    final left = total - used;
    return left.isNegative ? Duration.zero : left;
  }

  bool get clockRunning =>
      phase == DuelPhase.question && clock != null && _stoppedAt == null;

  // ---- Input ----

  bool _started = false;
  bool _gone = false;
  Completer<int?>? _pick;
  Completer<void>? _next;

  /// "I am ready." Runs the whole duel.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    while (!match.isOver) {
      await _playRound();
    }
    _show(() => phase = DuelPhase.finished);
  }

  void answer(int index) {
    final card = this.card;
    if (!canAnswer || card == null) return;
    // The second tap of a double tap on "Next" lands where an answer now is.
    if (_timeline.now - _shownAt < DuelRules.tapGuard) return;
    if (index < 0 || index >= card.options.length) return;
    yourPick = index;
    _pick!.complete(index);
  }

  void dropGavel() {
    if (!canDropGavel) return;
    match.armGavel(DuelSide.you);
    play(PfMoment.duelLocked);
    announce('Gavel set. It drops after this question.');
    _changed();
  }

  void next() {
    if (!waitingForNext || isPaused) return;
    waitingForNext = false;
    _next?.complete();
    _next = null;
    _changed();
  }

  void pause() {
    if (!_started || isPaused) return;
    // Once it is decided the duel counts, so "leave now and it does not
    // count" would be untrue. The result is two seconds away.
    if (match.isOver) return;
    _timeline.pause();
    _changed();
  }

  void resume() {
    if (!isPaused) return;
    _timeline.resume();
    _changed();
  }

  @override
  void dispose() {
    _gone = true;
    _timeline.end();
    super.dispose();
  }

  // ---- The fight ----

  static Duration _ms(int ms) => Duration(milliseconds: ms);

  void _changed() {
    if (!_gone) notifyListeners();
  }

  void _show(VoidCallback change) {
    if (_gone) return;
    change();
    notifyListeners();
  }

  Future<void> _playRound() async {
    match.beginRound();
    _show(() {
      phase = DuelPhase.roundIntro;
      card = null;
      clock = null;
      beat = null;
      roundResult = null;
      solo = null;
      _syncVitals();
    });
    play(PfMoment.duelRound);
    announce(
      'Round ${match.round}. ${match.isMatchPoint ? 'Match point.' : ''}',
    );
    await _timeline.wait(_ms(1050));
    play(PfMoment.duelFloor);
    await _timeline.wait(_ms(750));

    for (var slot = 0; slot < DuelDealer.slots; slot++) {
      final cards = _dealer.slot(slot, round: match.round);
      final quickfire = cards.length > 1;
      if (quickfire) play(PfMoment.duelQuickfire);
      // Quill drops a full Gavel as soon as it can.
      if (match.gavelReady(DuelSide.quill)) match.armGavel(DuelSide.quill);
      for (var i = 0; i < cards.length; i++) {
        await _ask(
          cards[i],
          quickfire ? DuelCardKind.quickfire : DuelCardKind.standard,
          quickfire
              ? 'Quickfire ${i + 1} of ${cards.length}'
              : 'Question ${slot + 1} of ${DuelDealer.slots}',
        );
        if (match.someoneFloored) break;
      }
      for (final side in DuelSide.values) {
        if (match.someoneFloored) break;
        if (match.gavelArmed(side)) await _gavel(side);
      }
      if (match.someoneFloored) break;
    }

    for (var i = 0; i < DuelRules.maxTiebreaks && match.isLevel; i++) {
      if (i == 0) play(PfMoment.duelQuickfire);
      await _ask(_dealer.quick(), DuelCardKind.tiebreak, 'Tiebreak');
    }

    final result = match.endRound();
    final over = match.isOver;
    if (over && !_gone) onFinished(this);
    final won = result.winner == DuelSide.you;
    _show(() {
      phase = DuelPhase.roundOver;
      roundResult = result;
    });
    play(
      over
          ? (won ? PfMoment.duelWin : PfMoment.duelLose)
          : won
              ? PfMoment.duelRoundWon
              : PfMoment.duelRoundLost,
    );
    announce(
      '${result.end == DuelRoundEnd.floored ? 'Floored!' : 'Time!'} '
      '${won ? 'You take' : 'Quill takes'} round ${match.round}, '
      '${result.yourStanding} to ${result.quillStanding}.',
    );
    await _timeline.wait(_ms(2000));
  }

  Future<void> _gavel(DuelSide side) async {
    match.dropGavel(side);
    _show(() {
      phase = DuelPhase.gavelIntro;
      solo = side;
      beat = null;
      _syncVitals();
    });
    play(PfMoment.duelGavelDrop);
    announce(
      side == DuelSide.you
          ? 'Gavel Drop. Answer this one for ${DuelRules.gavelDamage} damage.'
          : 'Quill drops the Gavel.',
    );
    await _timeline.wait(_ms(1300));
    await _ask(
      _dealer.exam(hard: true),
      DuelCardKind.gavel,
      'Gavel question',
      by: side,
    );
    _show(() => solo = null);
  }

  static bool _hasPortrait(DuelQuestion q) =>
      q.photo != null || (q.optionPhotos?.isNotEmpty ?? false);

  /// One card, from dealing it to the last beat it causes.
  Future<void> _ask(
    DuelQuestion first,
    DuelCardKind kind,
    String label, {
    DuelSide? by,
  }) async {
    var q = first;
    final ready = prepare?.call(q);
    if (ready != null && !await ready && _hasPortrait(q)) {
      q = _dealer.whoInWords();
    }
    // Leaving or pausing can happen while portraits load.
    await _timeline.wait(_ms(60));

    final pick = _pick = Completer<int?>();
    final total =
        by == DuelSide.quill ? null : DuelRules.clockFor(q.seconds, pace);
    // Quill keeps to the standard clock when there is none.
    final quillTotal = total ?? Duration(seconds: q.seconds);
    final plan = by == DuelSide.you
        ? null
        : _quillBot.plan(
            q,
            profile: _profile,
            yourStanding: match.vitals(DuelSide.you).standing,
            quillStanding: match.vitals(DuelSide.quill).standing,
            yourWins: match.wins(DuelSide.you),
            quillWins: match.wins(DuelSide.quill),
            gavel: by == DuelSide.quill,
          );
    _show(() {
      phase = DuelPhase.question;
      card = q;
      this.kind = kind;
      this.label = label;
      solo = by;
      clock = total;
      _shownAt = _timeline.now;
      _stoppedAt = null;
      yourPick = null;
      quillPick = null;
      quillLocked = false;
      beat = null;
    });
    announce('$label. ${q.stem}');

    if (by == DuelSide.quill) {
      await _timeline.wait(_ms(1600 + _random.nextInt(900)));
      await _settle(q, quillAnswer: DuelAnswer(index: plan!.index, used: 0));
      return;
    }

    final timeUp = total == null
        ? null
        : _timeline.schedule(total, () {
            if (!pick.isCompleted) pick.complete(null);
          });
    DuelTimer? quillLocks;
    if (plan != null) {
      quillLocks = _timeline.schedule(quillTotal * plan.used, () {
        _show(() => quillLocked = true);
      });
    }

    final index = await pick.future;
    timeUp?.cancel();
    final took = _timeline.now - _shownAt;
    _show(() => _stoppedAt = _timeline.now);
    play(index == null ? PfMoment.duelTime : PfMoment.duelLocked);

    final yours = index == null
        ? null
        : DuelAnswer(
            index: index,
            used: total == null ? 0 : _share(took, total),
            elapsed: took,
          );

    // Once the student has answered nobody waits for Quill: it hurries. Its
    // hit is still scored at the time it planned, or a fast student would be
    // making Quill hit harder.
    if (plan != null && !quillLocked) {
      final hurry = _ms(200 + _random.nextInt(900));
      final planned = quillTotal * plan.used - took;
      final wait = planned < hurry ? planned : hurry;
      quillLocks?.cancel();
      await _timeline.wait(wait.isNegative ? Duration.zero : wait);
      _show(() => quillLocked = true);
    }
    await _timeline.wait(_ms(260));

    _profile = _profile.afterAnswer(
      correct: index == q.answerIndex,
      used: pace.speedCounts ? (yours?.used ?? 1) : null,
    );
    await _settle(
      q,
      yourAnswer: yours,
      quillAnswer:
          plan == null ? null : DuelAnswer(index: plan.index, used: plan.used),
    );
  }

  static double _share(Duration part, Duration whole) =>
      (part.inMicroseconds / whole.inMicroseconds).clamp(0.0, 1.0);

  /// Shows the right answer, then plays out each beat.
  Future<void> _settle(
    DuelQuestion q, {
    DuelAnswer? yourAnswer,
    DuelAnswer? quillAnswer,
  }) async {
    final by = solo;
    final gavelWasReady = match.gavelReady(DuelSide.you);
    final beats = by == null
        ? match.resolve(q, you: yourAnswer, quill: quillAnswer)
        : [
            match.resolveGavel(
              q,
              side: by,
              answer: by == DuelSide.you ? yourAnswer : quillAnswer,
            ),
          ];
    final missed = by != DuelSide.quill && yourAnswer?.index != q.answerIndex;
    _show(() {
      phase = DuelPhase.reveal;
      quillPick = quillAnswer?.index;
    });
    final gavelNowReady = match.gavelReady(DuelSide.you) && !gavelWasReady;
    // One announcement: a second would cut off the right answer.
    announce(
      '${_summary(q, yourAnswer, beats)}'
      '${gavelNowReady ? ' Your Gavel is ready.' : ''}',
    );
    await _timeline.wait(_ms(420));

    for (final b in beats) {
      _show(() {
        beat = b;
        beatNumber++;
        you = b.you;
        quill = b.quill;
      });
      _playBeat(b);
      await _timeline.wait(
        switch (b) {
          DuelHit(floors: true) => _ms(1500),
          DuelHit(byGavel: true) => _ms(1200),
          DuelHit() => _ms(850),
          DuelMiss() => _ms(620),
        },
      );
    }
    if (gavelNowReady) {
      play(PfMoment.duelGavelReady);
      _changed();
    }

    if (pace == DuelPace.untimed) {
      final next = _next = Completer<void>();
      _show(() => waitingForNext = true);
      await next.future;
    } else if (missed) {
      // Long enough to read what the answer was.
      await _timeline.wait(_ms(q.isQuick ? 500 : 1100));
    } else {
      await _timeline.wait(_ms(q.isQuick ? 120 : 300));
    }
  }

  void _playBeat(DuelBeat b) {
    final yours = b.side == DuelSide.you;
    switch (b) {
      case DuelMiss():
        play(yours ? PfMoment.duelStumble : PfMoment.duelQuillStumble);
      case DuelHit(floors: true):
        play(PfMoment.duelKo);
      case DuelHit(byGavel: true):
        play(PfMoment.duelGavelLand);
      case DuelHit():
        final snap = b.grade == DuelGrade.snap;
        play(
          yours
              ? (snap ? PfMoment.duelSnap : PfMoment.duelHit)
              : (snap ? PfMoment.duelSnapTaken : PfMoment.duelHitTaken),
        );
        if (yours && b.you.chain >= 3) play(PfMoment.duelChain);
    }
  }

  /// Everything a card decided, in one sentence or two for a screen reader.
  String _summary(DuelQuestion q, DuelAnswer? yours, List<DuelBeat> beats) {
    final parts = <String>[];
    if (solo != DuelSide.quill) {
      parts.add(
        yours == null
            ? 'Out of time. The answer is ${q.answer}.'
            : yours.index == q.answerIndex
                ? 'Correct.'
                : 'Not quite. The answer is ${q.answer}.',
      );
    }
    for (final hit in beats.whereType<DuelHit>()) {
      parts.add(
        hit.side == DuelSide.you
            ? 'You hit Quill for ${hit.damage}.'
            : 'Quill hits you for ${hit.damage}.',
      );
    }
    for (final miss in beats.whereType<DuelMiss>()) {
      if (miss.side == DuelSide.quill) parts.add('Quill missed.');
    }
    parts.add(
      'You ${match.vitals(DuelSide.you).standing}, '
      'Quill ${match.vitals(DuelSide.quill).standing}.',
    );
    return parts.join(' ');
  }

  void _syncVitals() {
    you = match.vitals(DuelSide.you);
    quill = match.vitals(DuelSide.quill);
  }
}
