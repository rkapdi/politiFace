import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/audio/sound_service.dart';
import 'package:politiface/core/feedback/pf_feedback.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';

import '../../helpers/fake_sound_service.dart';

const _light = 'HapticFeedbackType.lightImpact';
const _medium = 'HapticFeedbackType.mediumImpact';
const _heavy = 'HapticFeedbackType.heavyImpact';

/// The design, restated: what every moment must sound and feel like. A new
/// [PfMoment] fails the first test until it gets a row here, so nothing is
/// added without a deliberate sound and haptic (or a deliberate nothing).
const _design = <PfMoment, (SoundEffect?, List<String>)>{
  PfMoment.answerRight: (SoundEffect.correct, [_medium]),
  PfMoment.answerRightInARow: (SoundEffect.streak, [_medium]),
  PfMoment.answerWrong: (SoundEffect.incorrect, [_heavy, _light]),
  PfMoment.revealRight: (SoundEffect.correct, [_medium]),
  PfMoment.revealWrong: (SoundEffect.incorrect, [_heavy, _light]),
  PfMoment.cardFlip: (SoundEffect.flip, [_light]),
  PfMoment.answerLocked: (null, [_medium]),
  PfMoment.timeLow: (null, [_light, _light]),
  PfMoment.complete: (SoundEffect.complete, [_heavy]),
  PfMoment.milestone: (SoundEffect.milestone, [_light, _medium, _heavy]),
  PfMoment.streakMilestone: (SoundEffect.streak, [_light, _medium, _heavy]),
  PfMoment.joined: (SoundEffect.joined, [_medium]),
  PfMoment.runEnded: (null, [_medium]),
  PfMoment.notice: (null, [_light]),
  PfMoment.error: (null, [_light, _light, _light]),
  PfMoment.duelRound: (SoundEffect.duelRound, [_heavy]),
  PfMoment.duelFloor: (SoundEffect.duelFloor, [_medium]),
  PfMoment.duelLocked: (SoundEffect.duelLock, [_medium]),
  PfMoment.duelTick: (SoundEffect.duelTick, []),
  PfMoment.duelHit: (SoundEffect.duelHit, [_medium]),
  PfMoment.duelSnap: (SoundEffect.duelHitSnap, [_medium]),
  PfMoment.duelHitTaken: (SoundEffect.duelHit, [_heavy]),
  PfMoment.duelSnapTaken: (SoundEffect.duelHitSnap, [_heavy]),
  PfMoment.duelStumble: (SoundEffect.duelStumble, [_heavy, _light]),
  PfMoment.duelQuillStumble: (SoundEffect.duelStumble, []),
  PfMoment.duelChain: (SoundEffect.duelChain, []),
  PfMoment.duelGavelReady: (SoundEffect.duelGavelReady, [_light]),
  PfMoment.duelGavelDrop: (SoundEffect.duelGavelDrop, [_medium]),
  PfMoment.duelGavelLand: (SoundEffect.duelGavelLand, [_heavy]),
  PfMoment.duelKo: (SoundEffect.duelKo, [_heavy]),
  PfMoment.duelTime: (SoundEffect.duelTime, [_light, _light]),
  PfMoment.duelQuickfire: (SoundEffect.duelQuickfire, [_medium]),
  PfMoment.duelRoundWon: (null, [_light, _medium, _heavy]),
  PfMoment.duelRoundLost: (null, [_medium]),
  PfMoment.duelWin: (SoundEffect.duelWin, [_light, _medium, _heavy]),
  PfMoment.duelLose: (SoundEffect.duelLose, [_medium]),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> haptics;
  late FakeSoundService sound;
  late PfFeedback feedback;

  setUp(() {
    haptics = [];
    sound = FakeSoundService();
    feedback = PfFeedback(sound)..screenReaderOn = () => false;
    PfHaptics.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        haptics.add(call.arguments as String);
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    PfHaptics.resetForTest();
  });

  test('every moment has a row in the design table', () {
    expect(_design.keys.toSet(), PfMoment.values.toSet());
  });

  for (final entry in _design.entries) {
    final moment = entry.key;
    final (wantSound, wantHaptics) = entry.value;
    test('${moment.name}: ${wantSound?.name ?? 'no sound'}, '
        '${wantHaptics.length} pulse(s)', () async {
      feedback.play(moment);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(sound.played, wantSound == null ? isEmpty : [wantSound]);
      expect(haptics, wantHaptics);
    });
  }

  test('an answer picks right, right in a row, or wrong', () async {
    feedback.answer(correct: true, inARowAfter: 4);
    feedback.answer(correct: true, inARowAfter: 5);
    feedback.answer(correct: false);
    feedback.answer(correct: true);
    expect(sound.played, [
      SoundEffect.correct,
      SoundEffect.streak,
      SoundEffect.incorrect,
      SoundEffect.correct,
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });

  test('with the haptics setting off, the sound still plays', () async {
    PfHaptics.enabled = false;
    feedback.play(PfMoment.answerWrong);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(sound.played, [SoundEffect.incorrect]);
    expect(haptics, isEmpty);
  });

  group('under VoiceOver', () {
    setUp(() => feedback.screenReaderOn = () => true);

    test('the sounds that answer your own tap still play', () async {
      feedback.play(PfMoment.answerRight);
      feedback.play(PfMoment.answerWrong);
      feedback.play(PfMoment.cardFlip);
      expect(sound.played, [
        SoundEffect.correct,
        SoundEffect.incorrect,
        SoundEffect.flip,
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });

    test('everything else is silent but still felt', () async {
      for (final moment in [
        PfMoment.revealRight,
        PfMoment.complete,
        PfMoment.milestone,
        PfMoment.streakMilestone,
        PfMoment.joined,
      ]) {
        haptics.clear();
        PfHaptics.resetForTest();
        feedback = PfFeedback(sound)..screenReaderOn = () => true;
        feedback.play(moment);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(haptics, isNotEmpty, reason: '${moment.name} must be felt');
      }
      expect(sound.played, isEmpty);
    });
  });

  group('celebrations', () {
    test('a second one waits for the first to finish', () async {
      var now = DateTime(2026, 11, 15, 12);
      feedback.clock = () => now;

      feedback.play(PfMoment.complete);
      expect(sound.played, [SoundEffect.complete]);

      // Home opens 100 ms later on a streak-milestone day.
      now = now.add(const Duration(milliseconds: 100));
      feedback.play(PfMoment.streakMilestone);
      expect(sound.played, [SoundEffect.complete], reason: 'must not overlap');

      // complete.wav is 720 ms, plus a short breath.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(sound.played, [SoundEffect.complete]);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(sound.played, [SoundEffect.complete, SoundEffect.streak]);
    });

    test('a third is dropped: by then the moment has passed', () async {
      final now = DateTime(2026, 11, 15, 12);
      feedback.clock = () => now;
      feedback.play(PfMoment.complete);
      feedback.play(PfMoment.streakMilestone);
      feedback.play(PfMoment.milestone);
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(sound.played, [SoundEffect.complete, SoundEffect.streak]);
    });

    test('once the first has finished, the next plays at once', () {
      var now = DateTime(2026, 11, 15, 12);
      feedback.clock = () => now;
      feedback.play(PfMoment.complete);
      now = now.add(const Duration(seconds: 2));
      feedback.play(PfMoment.milestone);
      expect(sound.played, [SoundEffect.complete, SoundEffect.milestone]);
    });

    test('answers are never queued behind a celebration', () {
      feedback.play(PfMoment.complete);
      feedback.play(PfMoment.answerRight);
      expect(sound.played, [SoundEffect.complete, SoundEffect.correct]);
    });
  });

  group('the sound files', () {
    /// Length of a PCM WAV file in milliseconds, from its header.
    int wavMs(String name) {
      final bytes = File('assets/audio/$name').readAsBytesSync();
      final data = ByteData.sublistView(bytes);
      final byteRate = data.getUint32(28, Endian.little);
      // Find the "data" chunk; it is not always at a fixed offset.
      var at = 12;
      while (at + 8 <= bytes.length) {
        final id = String.fromCharCodes(bytes.sublist(at, at + 4));
        final size = data.getUint32(at + 4, Endian.little);
        if (id == 'data') return (size * 1000 / byteRate).ceil();
        at += 8 + size + (size.isOdd ? 1 : 0);
      }
      fail('$name has no data chunk');
    }

    test('each recorded length matches its file', () {
      for (final effect in SoundEffect.values) {
        final actual = wavMs(effect.file);
        expect(
          effect.lengthMs,
          inInclusiveRange(actual, actual + 40),
          reason: '${effect.file} is $actual ms; update SoundEffect.lengthMs',
        );
      }
    });

    test('answer sounds stay short enough for a fast drill', () {
      expect(wavMs(SoundEffect.correct.file), lessThanOrEqualTo(500));
      expect(wavMs(SoundEffect.incorrect.file), lessThanOrEqualTo(500));
    });
  });
}
