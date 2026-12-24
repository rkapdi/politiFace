// lib/core/feedback/pf_feedback.dart
//
// One name per moment, one place that decides what it sounds and feels
// like.
//
// A screen says WHAT happened (`feedback.answer(correct: true)`,
// `feedback.play(PfMoment.complete)`) and gets the matching sound and
// haptic together. The table in [PfMoment] is the whole design: read it to
// see every moment the app marks, and change a row to change it everywhere.
//
// Rules that live here and nowhere else:
//
//   - Settings. Sound follows the "Sound effects" switch (inside
//     SoundService) and haptics the "Haptics" switch (inside PfHaptics).
//   - VoiceOver. Only the short sounds that answer the user's own tap play
//     under VoiceOver ([PfMoment.soundUnderVoiceOver]); everything else is
//     silent so it never talks over speech. Haptics always play.
//   - Celebrations queue. Two celebration moments never overlap: the
//     second waits for the first to finish, and a third is dropped.
//
// Haptics that last (the "thinking" pulse while a mock exam is scored,
// the ticks in a live question's last seconds) start here too, and run on
// the stream lane in core/haptics/pf_haptic_stream.dart. A count-up's
// ticks are fired by CountUpText itself, the way kit widgets fire taps.
//
// Plain taps stay silent on purpose. They go straight to PfHaptics (or to
// a kit widget, which calls it for them); sound is kept for moments.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../audio/sound_service.dart';
import '../audio/streak_sounds.dart';
import '../haptics/pf_haptic_stream.dart';
import '../haptics/pf_haptics.dart';

/// The haptic a moment gives. Each maps to one [PfHaptics] call.
enum PfHapticPattern {
  none,
  tap,
  notice,
  medium,
  heavy,
  correct,
  wrong,
  milestone,
  error,
  hurry;

  void fire() => switch (this) {
        none => null,
        tap => PfHaptics.tap(),
        notice => PfHaptics.notice(),
        medium => PfHaptics.medium(),
        heavy => PfHaptics.heavy(),
        correct => PfHaptics.correct(),
        wrong => PfHaptics.wrong(),
        milestone => PfHaptics.milestone(),
        error => PfHaptics.error(),
        hurry => PfHaptics.hurry(),
      };
}

/// Every moment the app marks with a sound, a haptic, or both.
///
/// `null` for a sound and [PfHapticPattern.none] are deliberate choices,
/// not gaps.
enum PfMoment {
  /// The user answered and was right.
  answerRight(
    SoundEffect.correct,
    PfHapticPattern.correct,
    soundUnderVoiceOver: true,
  ),

  /// Right again, on the 5th, 10th, 20th... in a row.
  answerRightInARow(
    SoundEffect.streak,
    PfHapticPattern.correct,
    soundUnderVoiceOver: true,
  ),

  /// The user answered and missed.
  answerWrong(
    SoundEffect.incorrect,
    PfHapticPattern.wrong,
    soundUnderVoiceOver: true,
  ),

  /// A live question was revealed and the student had it right.
  revealRight(SoundEffect.correct, PfHapticPattern.correct),

  /// A live question was revealed and the student had it wrong.
  revealWrong(SoundEffect.incorrect, PfHapticPattern.wrong),

  /// A study card was turned over.
  cardFlip(SoundEffect.flip, PfHapticPattern.tap, soundUnderVoiceOver: true),

  /// An answer was locked in during a live session. A firm pulse and no
  /// sound: a room full of phones should stay quiet until the reveal.
  answerLocked(null, PfHapticPattern.medium),

  /// A live question is about to close and the student has not answered.
  timeLow(null, PfHapticPattern.hurry),

  /// A round, a session, the diagnostic or a mock exam is finished.
  complete(SoundEffect.complete, PfHapticPattern.heavy, celebration: true),

  /// A mock exam passed, or a new readiness stage reached.
  milestone(
    SoundEffect.milestone,
    PfHapticPattern.milestone,
    celebration: true,
  ),

  /// A day-streak milestone (3, 7, 14, 30... days).
  streakMilestone(
    SoundEffect.streak,
    PfHapticPattern.milestone,
    celebration: true,
  ),

  /// Joined a class, or a live session is starting.
  joined(SoundEffect.joined, PfHapticPattern.medium, celebration: true),

  /// An Endless run was ended by the player.
  runEnded(null, PfHapticPattern.medium),

  /// A snack bar or an in-app message appeared.
  notice(null, PfHapticPattern.notice),

  /// Something did not work.
  error(null, PfHapticPattern.error),

  // ---- Duel ----
  //
  // For hits the haptic waits for the impact, which is where the swing in
  // the recording ends.

  /// A round is called.
  duelRound(SoundEffect.duelRound, PfHapticPattern.heavy),

  /// "Take the floor!"
  duelFloor(SoundEffect.duelFloor, PfHapticPattern.medium),

  /// An answer was locked in, or the Gavel set.
  duelLocked(
    SoundEffect.duelLock,
    PfHapticPattern.medium,
    soundUnderVoiceOver: true,
  ),

  /// One of the last seconds. Its haptic is the live countdown's.
  duelTick(SoundEffect.duelTick, PfHapticPattern.none),

  /// Your point lands on Quill.
  duelHit(
    SoundEffect.duelHit,
    PfHapticPattern.correct,
    hapticAfterMs: SoundEffect.duelImpactMs,
  ),
  duelSnap(
    SoundEffect.duelHitSnap,
    PfHapticPattern.correct,
    hapticAfterMs: SoundEffect.duelImpactMs,
  ),

  /// Quill's point lands on you: always the heavier one.
  duelHitTaken(
    SoundEffect.duelHit,
    PfHapticPattern.heavy,
    hapticAfterMs: SoundEffect.duelImpactMs,
  ),
  duelSnapTaken(
    SoundEffect.duelHitSnap,
    PfHapticPattern.heavy,
    hapticAfterMs: SoundEffect.duelImpactMs,
  ),

  /// You missed.
  duelStumble(SoundEffect.duelStumble, PfHapticPattern.wrong),

  /// Quill missed: heard, not felt.
  duelQuillStumble(SoundEffect.duelStumble, PfHapticPattern.none),

  /// Three or more right in a row, on top of the hit.
  duelChain(SoundEffect.duelChain, PfHapticPattern.none),

  duelGavelReady(SoundEffect.duelGavelReady, PfHapticPattern.notice),
  duelGavelDrop(SoundEffect.duelGavelDrop, PfHapticPattern.medium),
  duelGavelLand(
    SoundEffect.duelGavelLand,
    PfHapticPattern.heavy,
    hapticAfterMs: SoundEffect.duelImpactMs,
  ),

  /// The hit that ends a round.
  duelKo(
    SoundEffect.duelKo,
    PfHapticPattern.heavy,
    hapticAfterMs: SoundEffect.duelImpactMs,
  ),

  /// Your clock ran out.
  duelTime(SoundEffect.duelTime, PfHapticPattern.hurry),

  /// Quickfire or a tiebreak begins.
  duelQuickfire(SoundEffect.duelQuickfire, PfHapticPattern.medium),

  duelRoundWon(null, PfHapticPattern.milestone),
  duelRoundLost(null, PfHapticPattern.medium),
  duelWin(SoundEffect.duelWin, PfHapticPattern.milestone),
  duelLose(SoundEffect.duelLose, PfHapticPattern.medium);

  const PfMoment(
    this.sound,
    this.haptic, {
    this.celebration = false,
    this.soundUnderVoiceOver = false,
    this.hapticAfterMs = 0,
  });

  final SoundEffect? sound;
  final PfHapticPattern haptic;

  /// Celebrations queue behind each other instead of overlapping.
  final bool celebration;

  /// Whether the sound still plays while VoiceOver is on.
  final bool soundUnderVoiceOver;

  /// How long the haptic waits after the sound starts.
  final int hapticAfterMs;
}

class PfFeedback {
  PfFeedback(this._sound);

  final SoundService _sound;

  /// A breath between two queued celebrations.
  static const _celebrationGap = Duration(milliseconds: 150);

  /// The clock, replaceable in tests.
  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  /// Whether VoiceOver (or another screen reader) is on. Replaceable in
  /// tests.
  @visibleForTesting
  bool Function() screenReaderOn = _platformScreenReaderOn;

  static bool _platformScreenReaderOn() => WidgetsBinding
      .instance.platformDispatcher.accessibilityFeatures.accessibleNavigation;

  DateTime? _celebrationFreeAt;
  bool _celebrationWaiting = false;

  /// Marks [moment] with its sound and haptic.
  void play(PfMoment moment) {
    if (!moment.celebration) {
      _fire(moment);
      return;
    }
    final now = clock();
    final freeAt = _celebrationFreeAt;
    final length = Duration(milliseconds: moment.sound?.lengthMs ?? 0);
    if (freeAt == null || !now.isBefore(freeAt)) {
      _celebrationFreeAt = now.add(length + _celebrationGap);
      _fire(moment);
      return;
    }
    // One is playing. Queue this one behind it; a third is dropped, since
    // by then the moment has passed.
    if (_celebrationWaiting) return;
    _celebrationWaiting = true;
    _celebrationFreeAt = freeAt.add(length + _celebrationGap);
    Timer(freeAt.difference(now), () {
      _celebrationWaiting = false;
      _fire(moment);
    });
  }

  void _fire(PfMoment moment) {
    final sound = moment.sound;
    if (sound != null && (moment.soundUnderVoiceOver || !screenReaderOn())) {
      _sound.play(sound);
    }
    final after = moment.hapticAfterMs;
    if (after == 0) {
      moment.haptic.fire();
    } else {
      Timer(Duration(milliseconds: after), moment.haptic.fire);
    }
  }

  /// The user answered a question. [inARowAfter] is the count of right
  /// answers in a row including this one, where the screen tracks it.
  void answer({required bool correct, int inARowAfter = 0}) => play(
        !correct
            ? PfMoment.answerWrong
            : isInARowMilestone(inARowAfter)
                ? PfMoment.answerRightInARow
                : PfMoment.answerRight,
      );

  /// A live question was revealed to a student who had answered it.
  void reveal({required bool correct}) =>
      play(correct ? PfMoment.revealRight : PfMoment.revealWrong);

  // ---- Haptics that last ----

  /// Live class sessions are quieter than the rest of the app: many
  /// phones sit on desks at once.
  static const liveGain = 0.6;

  /// Seconds left on a live question when the countdown starts to be
  /// felt.
  static const countdownSeconds = 5;

  /// The app is working something out and the user is waiting on it. A
  /// soft pulse that fades by itself; call [stopThinking] when it is done.
  void startThinking() => PfHapticStream.startThinking();

  void stopThinking() => PfHapticStream.stopThinking();

  double? _countdownTickedAt;

  /// Call on every timer update of a live question the student has not
  /// answered. In the last [countdownSeconds] it gives ticks that speed up
  /// and firm up as time runs out. Where streams are not supported it
  /// gives the single [PfMoment.timeLow] cue instead.
  void countdown({required double remainingSeconds}) {
    if (remainingSeconds <= 0 || remainingSeconds > countdownSeconds) {
      _countdownTickedAt = null;
      return;
    }
    final last = _countdownTickedAt;
    if (!PfHapticStream.isSupported) {
      if (last == null) {
        _countdownTickedAt = remainingSeconds;
        play(PfMoment.timeLow);
      }
      return;
    }
    // One a second at first, then every 0.4 s, then every 0.2 s.
    final every = remainingSeconds > 3
        ? 1.0
        : remainingSeconds > 1.5
            ? 0.4
            : 0.2;
    if (last != null && last - remainingSeconds < every - 0.05) return;
    _countdownTickedAt = remainingSeconds;
    final urgency = 1 - remainingSeconds / countdownSeconds;
    PfHapticStream.tick(
      intensity: (0.35 + 0.5 * urgency) * liveGain,
      sharpness: 0.4 + 0.4 * urgency,
    );
  }

  /// The question changed or was answered: the next countdown starts
  /// fresh.
  void resetCountdown() => _countdownTickedAt = null;
}

final feedbackProvider = Provider<PfFeedback>(
  (ref) => PfFeedback(ref.read(soundServiceProvider)),
);
