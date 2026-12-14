// lib/core/haptics/pf_haptics.dart
//
// The one place the app touches the haptic engine.
//
// Every tap, answer, screen change and in-app notice goes through here, so
// the "Haptics" setting switches all of them off at once and each kind of
// moment always feels the same. Call sites name the MOMENT (a tap, a
// correct answer, a new screen), never the motor strength.
//
// Two classes of haptic, and one rule between them:
//
//   - LIGHT ones (select, tap, screen, notice) are incidental. One that
//     lands within [_minGap] of anything else is dropped, because two that
//     close blur into a single buzz.
//   - MOMENTS (medium, heavy, correct, wrong, milestone, error, hurry) are
//     what the player is waiting for. A moment is never dropped behind a
//     light haptic: it waits out the rest of the gap and then plays, so the
//     tap and the verdict stay two separate things. Only a second moment
//     arriving while one is already playing is dropped.
//
// Haptics are a second channel, never the only one: a wrong answer is also
// shown with an icon and a label, and announced to VoiceOver. Patterns
// differ by rhythm, not just by strength, so they can be told apart.
//
// Screens that also play a sound for the same moment should go through
// PfFeedback (core/feedback/pf_feedback.dart), which pairs the two.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

abstract final class PfHaptics {
  /// Master switch, mirrored from the "Haptics" setting. On by default.
  static bool enabled = true;

  /// Two haptics closer together than this blur into one buzz.
  static const _minGap = Duration(milliseconds: 70);

  /// The clock, replaceable in tests.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// When the engine is next free: the start of the last light haptic, or
  /// the last pulse of the last moment.
  static DateTime? _busyAt;
  static bool _busyWithMoment = false;

  static bool _claimLight() {
    if (!enabled) return false;
    final now = clock();
    final busy = _busyAt;
    if (busy != null && now.difference(busy) < _minGap) return false;
    _busyAt = now;
    _busyWithMoment = false;
    return true;
  }

  /// Plays [pulses] (offsets from the start of the pattern) as one moment.
  static void _moment(List<(Duration, Future<void> Function())> pulses) {
    if (!enabled) return;
    final now = clock();
    final busy = _busyAt;
    var wait = Duration.zero;
    if (busy != null) {
      final since = now.difference(busy);
      if (since < _minGap) {
        // Two moments on top of each other would blur: keep the first.
        if (_busyWithMoment) return;
        // Behind a tap: wait out the gap, then play in full.
        wait = _minGap - since;
      }
    }
    _busyAt = now.add(wait + pulses.last.$1);
    _busyWithMoment = true;
    for (final (offset, pulse) in pulses) {
      final at = wait + offset;
      if (at == Duration.zero) {
        unawaited(pulse());
      } else {
        Timer(at, () {
          if (enabled) unawaited(pulse());
        });
      }
    }
  }

  static const _zero = Duration.zero;
  static Duration _ms(int ms) => Duration(milliseconds: ms);

  // ---- Light haptics ----

  /// Picking between options: a tab, a chip, a list row, an answer tile.
  static void select() {
    if (_claimLight()) unawaited(HapticFeedback.selectionClick());
  }

  /// Pressing a button.
  static void tap() {
    if (_claimLight()) unawaited(HapticFeedback.lightImpact());
  }

  /// A new screen has finished arriving. The lightest tick there is.
  static void screen() {
    if (_claimLight()) unawaited(HapticFeedback.selectionClick());
  }

  /// An in-app notice appeared: a banner, a snack bar, a class message.
  static void notice() {
    if (_claimLight()) unawaited(HapticFeedback.lightImpact());
  }

  // ---- Moments ----

  /// A firm confirmation: a hard grade recorded, an answer locked in.
  static void medium() => _moment([(_zero, HapticFeedback.mediumImpact)]);

  /// A consequential action: finishing a round, deleting, resetting.
  static void heavy() => _moment([(_zero, HapticFeedback.heavyImpact)]);

  /// A correct answer: one firm pulse.
  static void correct() => _moment([(_zero, HapticFeedback.mediumImpact)]);

  /// A missed answer: a heavy pulse then a light one, so it differs from
  /// [correct] by rhythm.
  static void wrong() => _moment([
        (_zero, HapticFeedback.heavyImpact),
        (_ms(110), HapticFeedback.lightImpact),
      ]);

  /// A milestone: a streak day, a stage reached, a mock passed. Three
  /// pulses that build.
  static void milestone() => _moment([
        (_zero, HapticFeedback.lightImpact),
        (_ms(90), HapticFeedback.mediumImpact),
        (_ms(190), HapticFeedback.heavyImpact),
      ]);

  /// Something did not work: a rejected code, a failed save. Three quick
  /// light pulses, a rattle with no strong beat.
  static void error() => _moment([
        (_zero, HapticFeedback.lightImpact),
        (_ms(80), HapticFeedback.lightImpact),
        (_ms(160), HapticFeedback.lightImpact),
      ]);

  /// Time is nearly up: two light pulses, like a clock tick.
  static void hurry() => _moment([
        (_zero, HapticFeedback.lightImpact),
        (_ms(140), HapticFeedback.lightImpact),
      ]);

  /// Answer feedback in one call.
  static void answer({required bool isCorrect}) =>
      isCorrect ? correct() : wrong();

  /// Test hook: forget the last haptic so the gap rule starts clean.
  @visibleForTesting
  static void resetForTest() {
    _busyAt = null;
    _busyWithMoment = false;
    enabled = true;
    clock = DateTime.now;
  }
}

/// Gives a light tick when a new full screen has finished sliding in, and
/// when the user comes back from one. Sheets and dialogs are left alone:
/// the button that opened them already gave feedback.
///
/// Each navigator needs its own instance (the root one and every tab
/// branch), because an observer can only be attached to one navigator.
class PfHapticRouteObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // The first route is the app launching, not a screen change.
    if (previousRoute == null || route is! PageRoute) return;
    final animation = route.animation;
    if (animation == null || animation.status == AnimationStatus.completed) {
      PfHaptics.screen();
      return;
    }
    void listener(AnimationStatus status) {
      if (status == AnimationStatus.completed) {
        animation.removeStatusListener(listener);
        PfHaptics.screen();
      } else if (status == AnimationStatus.dismissed) {
        animation.removeStatusListener(listener);
      }
    }

    animation.addStatusListener(listener);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) PfHaptics.screen();
  }
}
