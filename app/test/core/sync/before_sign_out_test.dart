import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/sync/auth_service.dart';

void main() {
  tearDown(() => AuthService.beforeSignOut = null);

  test('runs the cleanup hook', () async {
    var ran = false;
    AuthService.beforeSignOut = () async => ran = true;
    await AuthService.runBeforeSignOut();
    expect(ran, isTrue);
  });

  test('a failing hook never blocks sign-out', () async {
    AuthService.beforeSignOut = () async => throw Exception('offline');
    await AuthService.runBeforeSignOut();
  });

  test('a hung hook is cut off', () async {
    AuthService.beforeSignOut =
        () => Future<void>.delayed(const Duration(hours: 1));
    final watch = Stopwatch()..start();
    await AuthService.runBeforeSignOut(limit: const Duration(milliseconds: 50));
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
