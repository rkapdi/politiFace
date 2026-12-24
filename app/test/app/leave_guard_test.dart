import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/app/leave_guard.dart';

void main() {
  test('leaving is allowed when no screen objects', () async {
    expect(await LeaveGuard.mayLeave(), isTrue);
  });

  test("the screen's answer decides, until it closes", () async {
    var agreed = false;
    final remove = LeaveGuard.register(() async => agreed);
    expect(await LeaveGuard.mayLeave(), isFalse);
    agreed = true;
    expect(await LeaveGuard.mayLeave(), isTrue);
    agreed = false;
    remove();
    expect(await LeaveGuard.mayLeave(), isTrue);
  });

  test('a screen that closes late does not remove the next one', () async {
    final removeOld = LeaveGuard.register(() async => true);
    final removeNew = LeaveGuard.register(() async => false);
    addTearDown(removeNew);
    removeOld();
    expect(await LeaveGuard.mayLeave(), isFalse);
  });

  test('a question that fails never traps the student', () async {
    addTearDown(LeaveGuard.register(() async => throw StateError('gone')));
    expect(await LeaveGuard.mayLeave(), isTrue);
  });
}
