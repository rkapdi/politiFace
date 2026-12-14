import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> fired;

  setUp(() {
    fired = [];
    PfHaptics.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        fired.add(call.arguments as String);
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    PfHaptics.resetForTest();
  });

  test('each moment maps to its own strength', () async {
    PfHaptics.select();
    PfHaptics.resetForTest();
    PfHaptics.tap();
    PfHaptics.resetForTest();
    PfHaptics.correct();
    await Future<void>.delayed(Duration.zero);
    expect(fired, [
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.lightImpact',
      'HapticFeedbackType.mediumImpact',
    ]);
  });

  test('nothing fires when the setting is off', () async {
    PfHaptics.enabled = false;
    PfHaptics.tap();
    PfHaptics.correct();
    PfHaptics.wrong();
    PfHaptics.screen();
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(fired, isEmpty);
  });

  test('two haptics in the same instant collapse into one', () async {
    PfHaptics.tap();
    PfHaptics.screen();
    await Future<void>.delayed(Duration.zero);
    expect(fired, hasLength(1));
  });

  test('a missed answer is a double pulse, a correct one is single', () async {
    PfHaptics.answer(isCorrect: false);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(fired, [
      'HapticFeedbackType.heavyImpact',
      'HapticFeedbackType.lightImpact',
    ]);
    fired.clear();
    PfHaptics.resetForTest();
    PfHaptics.answer(isCorrect: true);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(fired, ['HapticFeedbackType.mediumImpact']);
  });

  const light = 'HapticFeedbackType.lightImpact';
  const medium = 'HapticFeedbackType.mediumImpact';
  const heavy = 'HapticFeedbackType.heavyImpact';

  test('a verdict right after a tap waits its turn and is never dropped',
      () async {
    PfHaptics.tap();
    PfHaptics.correct();
    await Future<void>.delayed(Duration.zero);
    expect(fired, [light], reason: 'the verdict must not blur into the tap');
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(fired, [light, medium]);
  });

  test('a missed answer after a tap still gives both of its pulses',
      () async {
    PfHaptics.tap();
    PfHaptics.wrong();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fired, [light, heavy, light]);
  });

  test('a completion after a tap is felt', () async {
    PfHaptics.tap();
    PfHaptics.heavy();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(fired, [light, heavy]);
  });

  test('two moments on top of each other keep the first', () async {
    PfHaptics.heavy();
    PfHaptics.correct();
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(fired, [heavy]);
  });

  test('a tap in the middle of a pattern is dropped', () async {
    PfHaptics.wrong();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    PfHaptics.tap();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(fired, [heavy, light]);
  });

  test('a tap after a pattern has finished is felt', () async {
    PfHaptics.wrong();
    await Future<void>.delayed(const Duration(milliseconds: 260));
    PfHaptics.tap();
    await Future<void>.delayed(Duration.zero);
    expect(fired, [heavy, light, light]);
  });

  test('milestone, error and hurry differ by rhythm', () async {
    PfHaptics.milestone();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fired, [light, medium, heavy]);

    fired.clear();
    PfHaptics.resetForTest();
    PfHaptics.error();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fired, [light, light, light]);

    fired.clear();
    PfHaptics.resetForTest();
    PfHaptics.hurry();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fired, [light, light]);
  });

  test('a pattern stops if the setting is switched off midway', () async {
    PfHaptics.milestone();
    PfHaptics.enabled = false;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(fired, [light]);
  });

  testWidgets('a screen change ticks once, and launch does not',
      (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        navigatorObservers: [PfHapticRouteObserver()],
        home: const Scaffold(body: Text('first')),
      ),
    );
    await tester.pumpAndSettle();
    expect(fired, isEmpty, reason: 'launch is not a screen change');

    nav.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('second')),
      ),
    );
    await tester.pumpAndSettle();
    expect(fired, ['HapticFeedbackType.selectionClick']);

    // Going back ticks once more.
    fired.clear();
    PfHaptics.resetForTest();
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(fired, ['HapticFeedbackType.selectionClick']);
  });
}
