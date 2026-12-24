// When the person first actually has the app open in this process.
//
// iOS also starts the app in the background, with nobody looking: to deliver
// a silent push, to run the background refresh, or to warm it up. It then
// suspends the process within seconds, often for hours. Network work started
// in that window is frozen mid-request and fails when the process wakes: the
// socket is gone ("Bad file descriptor") or the access token in the request
// has expired ("JWT expired"). So work that only matters to a person using
// the app waits for this.

import 'dart:async';

import 'package:flutter/widgets.dart';

class FirstForeground with WidgetsBindingObserver {
  FirstForeground() {
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _reached.complete();
    } else {
      WidgetsBinding.instance.addObserver(this);
    }
  }

  final _reached = Completer<void>();

  /// Whether the app has been in the foreground since the process started.
  bool get isReached => _reached.isCompleted;

  /// Completes the first time the app is in the foreground. Never completes
  /// in a process that only ever runs in the background.
  Future<void> get reached => _reached.future;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    WidgetsBinding.instance.removeObserver(this);
    if (!_reached.isCompleted) _reached.complete();
  }
}
