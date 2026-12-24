// lib/app/leave_guard.dart
//
// A notification tap moves the student with go(), which a screen's back
// guard (PopScope) never sees. A screen that must not be left by accident,
// a duel in progress, registers here and is asked first.

/// Returns true to let the tap through, false to stay.
typedef ConfirmLeave = Future<bool> Function();

class LeaveGuard {
  LeaveGuard._();

  static ConfirmLeave? _current;

  /// Registers [confirm]; returns a function that removes it again (only if
  /// it is still the registered one).
  static void Function() register(ConfirmLeave confirm) {
    _current = confirm;
    return () {
      if (identical(_current, confirm)) _current = null;
    };
  }

  /// True when nothing objects, or the student agreed to leave.
  static Future<bool> mayLeave() async {
    final confirm = _current;
    if (confirm == null) return true;
    try {
      return await confirm();
    } catch (_) {
      return true;
    }
  }
}
