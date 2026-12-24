import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/duel/application/duel_timeline.dart';

void main() {
  const ms = Duration(milliseconds: 1);

  testWidgets('a pause keeps exactly the time that was left', (tester) async {
    var clock = DateTime.utc(2027);
    Future<void> pass(int n) async {
      clock = clock.add(ms * n);
      await tester.pump(ms * n);
    }

    final timeline = DuelTimeline(clock: () => clock);
    addTearDown(timeline.end);
    var fired = false;
    timeline.schedule(ms * 100, () => fired = true);

    await pass(60);
    timeline.pause();
    await pass(5000);
    expect(fired, isFalse, reason: 'time stands still while paused');

    timeline.resume();
    await pass(39);
    expect(fired, isFalse, reason: '1 ms is still left');
    await pass(1);
    expect(fired, isTrue);
    expect(timeline.now, ms * 100);
  });

  testWidgets('nothing fires once the duel has ended', (tester) async {
    final timeline = DuelTimeline();
    var fired = false;
    timeline
      ..schedule(ms * 10, () => fired = true)
      ..end()
      ..schedule(ms * 10, () => fired = true)
      ..resume();
    await tester.pump(ms * 50);
    expect(fired, isFalse);
  });
}
