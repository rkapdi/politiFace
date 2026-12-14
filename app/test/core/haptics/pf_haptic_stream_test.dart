import 'package:flutter/animation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/feedback/pf_feedback.dart';
import 'package:politiface/core/haptics/pf_haptic_stream.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';

import '../../helpers/fake_sound_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Calls that reached the native stream channel.
  late List<MethodCall> stream;

  /// Plain taps that reached Flutter's own haptics.
  late List<String> taps;

  /// What the fake native side answers to a play call.
  late bool nativePlays;

  setUp(() {
    stream = [];
    taps = [];
    nativePlays = true;
    PfHaptics.resetForTest();
    PfHapticStream.resetForTest(supported: true);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(PfHapticStream.channel, (call) async {
      stream.add(call);
      return nativePlays;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        taps.add(call.arguments as String);
      }
      return null;
    });
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(PfHapticStream.channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    PfHaptics.resetForTest();
    PfHapticStream.resetForTest();
  });

  List<String> methods() => [for (final c in stream) c.method];

  group('thinking', () {
    test('starts a pulse that is set to fade by itself, and stops', () async {
      PfHapticStream.startThinking();
      PfHapticStream.stopThinking();
      await Future<void>.delayed(Duration.zero);
      expect(methods(), ['startThinking', 'stopThinking']);
      final args = stream.first.arguments as Map;
      expect(args['hold'], 2.5);
      expect(args['fade'], 1.5);
      expect(
        (args['hold'] as double) + (args['fade'] as double),
        lessThanOrEqualTo(5),
        reason: 'a slow network must never buzz for long',
      );
      expect(args['intensity'], lessThan(0.6), reason: 'it is a soft pulse');
    });

    test('follows the Haptics setting', () async {
      PfHaptics.enabled = false;
      PfHapticStream.startThinking();
      await Future<void>.delayed(Duration.zero);
      expect(stream, isEmpty);
    });
  });

  group('ticks', () {
    test('are capped at fourteen a second', () async {
      var now = DateTime(2026, 11, 15, 12);
      PfHapticStream.clock = () => now;
      var sent = 0;
      // 100 ticks asked for, one every 10 ms, across one second.
      for (var i = 0; i < 100; i++) {
        if (PfHapticStream.tick()) sent++;
        now = now.add(const Duration(milliseconds: 10));
      }
      await Future<void>.delayed(Duration.zero);
      expect(sent, lessThanOrEqualTo(PfHapticStream.maxTicksPerSecond));
      expect(sent, greaterThanOrEqualTo(12));
      expect(stream, hasLength(sent));
    });

    test('carry their intensity and sharpness, clamped', () async {
      PfHapticStream.tick(intensity: 1.7, sharpness: 0.8);
      await Future<void>.delayed(Duration.zero);
      final args = stream.single.arguments as Map;
      expect(args['intensity'], 1.0);
      expect(args['sharpness'], 0.8);
    });

    test('do not go through the 70 ms rule of the tap lane', () async {
      var now = DateTime(2026, 11, 15, 12);
      PfHaptics.clock = () => now;
      PfHapticStream.clock = () => now;
      PfHaptics.tap();
      expect(PfHapticStream.tick(), isTrue, reason: 'a tap must not block it');
      now = now.add(const Duration(milliseconds: 100));
      PfHaptics.tap();
      await Future<void>.delayed(Duration.zero);
      expect(taps, hasLength(2), reason: 'a tick must not block a tap');
    });

    test('follow the Haptics setting', () async {
      PfHaptics.enabled = false;
      expect(PfHapticStream.tick(), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(stream, isEmpty);
    });
  });

  group('count-up', () {
    test('tick times follow the number and respect the cap', () {
      final times = countUpTickTimes(
        steps: 63,
        duration: const Duration(milliseconds: 700),
      );
      expect(times, isNotEmpty);
      expect(times.length, lessThanOrEqualTo(10));
      expect(times.last, lessThanOrEqualTo(0.7));
      for (var i = 1; i < times.length; i++) {
        expect(
          times[i] - times[i - 1],
          greaterThanOrEqualTo(1 / PfHapticStream.maxTicksPerSecond - 1e-9),
        );
      }
    });

    test('a small number ticks once per step', () {
      final times = countUpTickTimes(
        steps: 3,
        duration: const Duration(milliseconds: 700),
        curve: Curves.linear,
      );
      expect(times, hasLength(3));
    });

    test('zero gives nothing', () {
      expect(
        countUpTickTimes(steps: 0, duration: const Duration(seconds: 1)),
        isEmpty,
      );
      PfHapticStream.countUp(steps: 0, duration: const Duration(seconds: 1));
      expect(stream, isEmpty);
    });

    test('is handed over as one pattern that ends on a firmer beat',
        () async {
      PfHapticStream.countUp(
        steps: 40,
        duration: const Duration(milliseconds: 700),
      );
      await Future<void>.delayed(Duration.zero);
      expect(methods(), ['playPattern']);
      final events = ((stream.single.arguments as Map)['events'] as List)
          .cast<Map<Object?, Object?>>();
      final last = events.last;
      expect(last['t'], 0.7);
      for (final e in events.take(events.length - 1)) {
        expect(e['i']! as double, lessThan(last['i']! as double));
        expect(0.7 - (e['t']! as double), greaterThanOrEqualTo(0.09));
      }
    });

    test('without a final beat the last event is an ordinary tick', () async {
      PfHapticStream.countUp(
        steps: 40,
        duration: const Duration(milliseconds: 700),
        finalBeat: false,
      );
      await Future<void>.delayed(Duration.zero);
      final events = ((stream.single.arguments as Map)['events'] as List)
          .cast<Map<Object?, Object?>>();
      expect(events.last['i']! as double, lessThan(0.7));
    });
  });

  group('where streams are not available', () {
    setUp(PfHapticStream.resetForTest);

    test('thinking and ticks do nothing, without errors', () async {
      PfHapticStream.startThinking();
      PfHapticStream.stopThinking();
      expect(PfHapticStream.tick(), isFalse);
      PfHapticStream.stopCountUp();
      await Future<void>.delayed(Duration.zero);
      expect(stream, isEmpty);
      expect(taps, isEmpty);
    });

    test('a count-up still lands on one plain tap', () async {
      PfHapticStream.countUp(
        steps: 40,
        duration: const Duration(milliseconds: 100),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(stream, isEmpty);
      expect(taps, ['HapticFeedbackType.mediumImpact']);
    });

    test('a count-up that is cancelled gives nothing', () async {
      PfHapticStream.countUp(
        steps: 40,
        duration: const Duration(milliseconds: 100),
      );
      PfHapticStream.stopCountUp();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(taps, isEmpty);
    });

    test('warmUp treats a missing channel as not supported', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PfHapticStream.channel, null);
      await PfHapticStream.warmUp();
      expect(PfHapticStream.isSupported, isFalse);
    });
  });

  test('an engine that will not start falls back to a plain tap', () async {
    nativePlays = false;
    PfHapticStream.countUp(
      steps: 40,
      duration: const Duration(milliseconds: 100),
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(methods(), ['playPattern']);
    expect(taps, ['HapticFeedbackType.mediumImpact']);
  });

  group('live countdown', () {
    late PfFeedback feedback;
    setUp(() => feedback = PfFeedback(FakeSoundService()));

    test('ticks speed up and firm up in the last five seconds', () async {
      final at = <double>[];
      final intensities = <double>[];
      var seen = 0;
      // The controller updates five times a second.
      for (var left = 8.0; left > 0.05; left -= 0.2) {
        final now = DateTime(2026, 11, 15, 12)
            .add(Duration(milliseconds: ((8 - left) * 1000).round()));
        PfHapticStream.clock = () => now;
        feedback.countdown(remainingSeconds: left);
        await Future<void>.delayed(Duration.zero);
        if (stream.length > seen) {
          seen = stream.length;
          at.add(left);
          intensities.add((stream.last.arguments as Map)['intensity'] as double);
        }
      }
      expect(at.first, lessThanOrEqualTo(5), reason: 'nothing before 5 s');
      expect(at.first, greaterThan(4.5));
      // Gaps shrink: about a second apart early, a fifth of a second late.
      expect(at[0] - at[1], closeTo(1, 0.21));
      expect(at[at.length - 2] - at.last, closeTo(0.2, 0.05));
      expect(intensities.last, greaterThan(intensities.first));
      expect(
        intensities.last,
        lessThanOrEqualTo(PfFeedback.liveGain),
        reason: 'a classroom of phones stays quiet',
      );
      expect(at.length, inInclusiveRange(10, 18));
    });

    test('is one plain cue where streams are not available', () async {
      PfHapticStream.resetForTest();
      for (var left = 6.0; left > 0.05; left -= 0.2) {
        feedback.countdown(remainingSeconds: left);
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(stream, isEmpty);
      expect(taps, [
        'HapticFeedbackType.lightImpact',
        'HapticFeedbackType.lightImpact',
      ]);
    });

    test('starts fresh for the next question', () async {
      feedback.countdown(remainingSeconds: 4.8);
      feedback.resetCountdown();
      PfHapticStream.resetForTest(supported: true);
      feedback.countdown(remainingSeconds: 4.8);
      await Future<void>.delayed(Duration.zero);
      expect(methods(), ['tick', 'tick']);
    });
  });
}
