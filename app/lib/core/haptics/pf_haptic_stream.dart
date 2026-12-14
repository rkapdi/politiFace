// lib/core/haptics/pf_haptic_stream.dart
//
// The second lane of the haptics layer: haptics that last, where PfHaptics
// only has single taps.
//
//   - THINKING: a soft pulse that rises and falls while the app is working
//     something out (scoring a mock exam). It fades out by itself after a
//     few seconds, so a slow network never buzzes for long.
//   - TICKS: very light taps that follow content as it appears: a score
//     counting up, a timer running out. Capped at [maxTicksPerSecond], so
//     fast content feels like a texture and slow content like single taps.
//
// This lane has its own rate cap and does not go through PfHaptics' 70 ms
// rule, which would swallow a stream. It still obeys the same "Haptics"
// setting (PfHaptics.enabled).
//
// It talks to Core Haptics through a small channel in
// ios/Runner/AppDelegate.swift, because Flutter's own HapticFeedback has
// no intensity control. Where that is missing (the Simulator, an iPad,
// widget tests, an engine that will not start) every call degrades
// quietly: no pulse, no ticks, and a plain PfHaptics tap where a final
// beat was promised. Nothing here throws.
//
// Keep it rare. A stream is for a moment worth a second or two of
// attention, never for ordinary loading or anything that lasts longer
// than a few seconds.

import 'dart:async';

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'pf_haptics.dart';

/// The moments (seconds from the start) at which a number counting from 0
/// to [steps] over [duration] along [curve] visibly changes, thinned so
/// that no two are closer than 1/[maxPerSecond] of a second.
///
/// Matches CountUpText, which shows `value.round()`.
List<double> countUpTickTimes({
  required int steps,
  required Duration duration,
  Curve curve = Curves.easeOutCubic,
  int maxPerSecond = PfHapticStream.maxTicksPerSecond,
}) {
  if (steps <= 0 || duration <= Duration.zero) return const [];
  final total = duration.inMicroseconds / Duration.microsecondsPerSecond;
  final minGap = 1 / maxPerSecond;
  final times = <double>[];
  var shown = 0;
  var last = -minGap;
  const samples = 240;
  for (var k = 1; k <= samples; k++) {
    final t = k / samples;
    final value = (curve.transform(t) * steps).round();
    if (value <= shown) continue;
    shown = value;
    final at = t * total;
    if (at - last >= minGap) {
      times.add(at);
      last = at;
    }
  }
  return times;
}

abstract final class PfHapticStream {
  @visibleForTesting
  static const channel = MethodChannel('app.politiface/haptics');

  /// The cap on ticks. Faster than this and separate ticks blur into a
  /// buzz.
  static const maxTicksPerSecond = 14;
  static const _minTickGap =
      Duration(microseconds: Duration.microsecondsPerSecond ~/ 14);

  /// How long the thinking pulse holds, then how long it takes to fade.
  static const thinkingHold = Duration(milliseconds: 2500);
  static const thinkingFade = Duration(milliseconds: 1500);

  /// The clock, replaceable in tests.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  static bool _asked = false;
  static bool _supported = false;
  static DateTime? _lastTick;
  static Timer? _fallbackBeat;

  /// Whether this device can play streams. False until [warmUp] has
  /// answered, and for good on hardware without a Taptic Engine.
  static bool get isSupported => _supported;

  /// Asks the device once whether it supports Core Haptics. Call at app
  /// start; safe to call again.
  static Future<void> warmUp() async {
    if (_asked) return;
    _asked = true;
    _supported = await _call('isSupported');
  }

  static Future<bool> _call(String method, [Map<String, Object?>? args]) async {
    try {
      return await channel.invokeMethod<bool>(method, args) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static double _unit(double v) => v.clamp(0.0, 1.0);

  // ---- Thinking ----

  /// Starts the soft pulse. It fades out by itself after [thinkingHold]
  /// plus [thinkingFade]; call [stopThinking] when the wait ends sooner.
  /// [gain] scales it down for places that should be quieter.
  static void startThinking({double gain = 1}) {
    if (!PfHaptics.enabled || !_supported) return;
    unawaited(
      _call('startThinking', {
        'intensity': _unit(0.45 * gain),
        'period': 0.9,
        'hold': thinkingHold.inMilliseconds / 1000,
        'fade': thinkingFade.inMilliseconds / 1000,
      }),
    );
  }

  static void stopThinking() {
    if (!_supported) return;
    unawaited(_call('stopThinking'));
  }

  // ---- Ticks ----

  /// One light tick, unless one fired less than a fourteenth of a second
  /// ago. Returns whether it was sent.
  static bool tick({double intensity = 0.4, double sharpness = 0.5}) {
    if (!PfHaptics.enabled || !_supported) return false;
    final now = clock();
    final last = _lastTick;
    if (last != null && now.difference(last) < _minTickGap) return false;
    _lastTick = now;
    unawaited(
      _call('tick', {
        'intensity': _unit(intensity),
        'sharpness': _unit(sharpness),
      }),
    );
    return true;
  }

  /// Ticks that follow a number counting from 0 to [steps] over
  /// [duration], growing slightly firmer, with a firm last beat when
  /// [finalBeat] is set. The whole run is handed to the engine at once so
  /// it stays in step with the animation.
  ///
  /// Without stream support only the last beat remains, as a plain tap.
  static void countUp({
    required int steps,
    required Duration duration,
    Curve curve = Curves.easeOutCubic,
    bool finalBeat = true,
    double gain = 1,
  }) {
    if (!PfHaptics.enabled || steps <= 0) return;
    _fallbackBeat?.cancel();
    if (!_supported) {
      if (finalBeat) _fallbackBeat = Timer(duration, PfHaptics.medium);
      return;
    }
    final end = duration.inMicroseconds / Duration.microsecondsPerSecond;
    final times = countUpTickTimes(
      steps: steps,
      duration: duration,
      curve: curve,
    );
    // Leave room for the last beat to stand on its own.
    if (finalBeat) times.removeWhere((t) => end - t < 0.09);
    final events = <Map<String, double>>[
      for (var i = 0; i < times.length; i++)
        {
          't': times[i],
          'i': _unit(
            (0.3 + 0.25 * (times.length < 2 ? 1 : i / (times.length - 1))) *
                gain,
          ),
          's': 0.6,
        },
      if (finalBeat) {'t': end, 'i': _unit(0.9 * gain), 's': 0.5},
    ];
    if (events.isEmpty) return;
    final started = clock();
    unawaited(
      _call('playPattern', {'events': events}).then((played) {
        if (played || !finalBeat) return;
        // The engine would not start: keep the promise of a last beat.
        final left = duration - clock().difference(started);
        _fallbackBeat = Timer(
          left.isNegative ? Duration.zero : left,
          PfHaptics.medium,
        );
      }),
    );
  }

  /// Stops a [countUp] that is still running (its screen went away).
  static void stopCountUp() {
    _fallbackBeat?.cancel();
    _fallbackBeat = null;
    if (!_supported) return;
    unawaited(_call('stopPattern'));
  }

  /// Test hook: forget everything, and say whether streams are supported.
  @visibleForTesting
  static void resetForTest({bool supported = false}) {
    _fallbackBeat?.cancel();
    _fallbackBeat = null;
    _lastTick = null;
    clock = DateTime.now;
    _asked = true;
    _supported = supported;
  }
}
