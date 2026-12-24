// lib/features/duel/application/duel_timeline.dart
//
// The clock a duel runs on. Everything timed in a fight (the question
// clock, Quill thinking, the pauses between beats) is scheduled here, so
// one call freezes all of it when the app leaves the screen and one call
// ends all of it when the student does.

import 'dart:async';

class DuelTimeline {
  DuelTimeline({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;

  final _pending = <DuelTimer>{};
  Duration _banked = Duration.zero;
  late DateTime _since = _clock();
  bool _paused = false;
  bool _ended = false;

  bool get isPaused => _paused;

  /// Running time, not counting pauses.
  Duration get now {
    if (_paused) return _banked;
    final run = _clock().difference(_since);
    // The device clock can be set back mid-fight.
    return run.isNegative ? _banked : _banked + run;
  }

  DuelTimer schedule(Duration after, void Function() action) {
    final timer = DuelTimer._(this, now + after, action);
    if (_ended) return timer;
    _pending.add(timer);
    if (!_paused) timer._arm(after);
    return timer;
  }

  /// Completes after [d] of running time, and never once [end] is called:
  /// whatever was waiting simply stops there.
  Future<void> wait(Duration d) {
    final done = Completer<void>();
    schedule(d, done.complete);
    return done.future;
  }

  void pause() {
    if (_paused || _ended) return;
    _banked = now;
    _paused = true;
    for (final t in _pending) {
      t._timer?.cancel();
    }
  }

  void resume() {
    if (!_paused || _ended) return;
    _paused = false;
    _since = _clock();
    for (final t in _pending) {
      final left = t._due - _banked;
      t._arm(left.isNegative ? Duration.zero : left);
    }
  }

  void end() {
    _ended = true;
    for (final t in _pending) {
      t._timer?.cancel();
    }
    _pending.clear();
  }
}

class DuelTimer {
  DuelTimer._(this._timeline, this._due, this._action);

  final DuelTimeline _timeline;
  final Duration _due;
  final void Function() _action;
  Timer? _timer;

  void _arm(Duration after) {
    _timer?.cancel();
    _timer = Timer(after, () {
      _timeline._pending.remove(this);
      _action();
    });
  }

  void cancel() {
    _timer?.cancel();
    _timeline._pending.remove(this);
  }
}
