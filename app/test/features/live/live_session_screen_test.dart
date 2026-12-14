// The live question screen, rendered against a fake API (no network, no
// database, no Realtime): options come from the jsonb options shape
// [{key, text}], a tap locks the choice, and nothing on screen leaks the
// correct answer before the reveal.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/audio/sound_service.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';
import 'package:politiface/features/live/application/live_session_controller.dart';
import 'package:politiface/features/live/data/live_session_api.dart';
import 'package:politiface/features/live/presentation/live_session_screen.dart';
import 'package:politiface/features/shared/widgets/pf/pf_kit.dart';

import '../../helpers/fake_sound_service.dart';

const _args =
    LiveSessionArgs(sessionId: 'session-1', title: 'Federalism pop quiz');

class FakeLiveSessionApi implements LiveSessionApi {
  FakeLiveSessionApi(this.snapshot);

  LiveQuestionState snapshot;
  final submissions = <String>[];
  int participantCountValue = 0;

  @override
  Future<ActiveLiveSession?> activeSession(String cohortId) async => null;

  @override
  Future<JoinedLiveSession> joinByCode(String code) async =>
      throw UnimplementedError();

  @override
  Future<void> enterLiveSession(String sessionId) async {}

  @override
  Future<int> participantCount(String sessionId) async => participantCountValue;

  @override
  Future<LiveQuestionState> question(String sessionId) async => snapshot;

  @override
  Future<void> submitAnswer({
    required String sessionId,
    required String questionId,
    required String key,
  }) async {
    submissions.add(key);
  }

  @override
  Future<LiveRevealData> reveal(String sessionId) async =>
      throw UnimplementedError();

  @override
  Future<List<LiveStanding>> scoreboard(String sessionId) async => const [];
}

void main() {
  testWidgets('question renders jsonb options, tap locks, no answer leak',
      (tester) async {
    // The exact wire shape get_live_question returns during the question
    // phase, options as jsonb [{key, text}].
    final snapshot = LiveQuestionState.fromJson({
      'status': 'question',
      'index': 0,
      'total': 5,
      'question_seconds': 20,
      'started_at': DateTime.now().toUtc().toIso8601String(),
      'question': {
        'id': 'q-0',
        'stem': 'How many branches does the federal government have?',
        'options': [
          {'key': 'a', 'text': 'Two'},
          {'key': 'b', 'text': 'Three'},
          {'key': 'c', 'text': 'Four'},
        ],
      },
    });
    final api = FakeLiveSessionApi(snapshot);
    final controller = LiveSessionController(api: api, args: _args);
    await controller.refresh();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          liveSessionApiProvider.overrideWithValue(api),
          liveSessionControllerProvider.overrideWith((ref, args) => controller),
        ],
        child: const MaterialApp(home: LiveSessionScreen(args: _args)),
      ),
    );
    await tester.pump();

    // The question and every option from the jsonb shape are on screen.
    expect(
      find.text('How many branches does the federal government have?'),
      findsOneWidget,
    );
    expect(find.text('Two'), findsOneWidget);
    expect(find.text('Three'), findsOneWidget);
    expect(find.text('Four'), findsOneWidget);
    expect(find.text('Question 1 of 5'), findsOneWidget);
    expect(find.text('Locked in'), findsNothing);

    // Tap an option: it locks visually and reaches the server once.
    await tester.tap(find.text('Three'));
    await tester.pump();
    expect(find.text('Locked in'), findsOneWidget);
    expect(api.submissions, ['b']);

    // A second tap on another option changes nothing: fire-once.
    await tester.tap(find.text('Four'), warnIfMissed: false);
    await tester.pump();
    expect(api.submissions, ['b']);

    // No correctness leak before the reveal: no verdict icons, no verdict
    // words, no explanation.
    expect(find.byIcon(Icons.check_circle), findsNothing);
    expect(find.byIcon(Icons.cancel), findsNothing);
    // The reveal's own marks: the banner icons and the tile badges.
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
    expect(find.byIcon(Icons.cancel_outlined), findsNothing);
    for (final badge in [Icons.check_rounded, Icons.close_rounded]) {
      expect(
        find.descendant(
          of: find.byType(PfOptionTile),
          matching: find.byIcon(badge),
        ),
        findsNothing,
      );
    }
    expect(
      find.textContaining(RegExp('correct', caseSensitive: false)),
      findsNothing,
    );
    expect(find.textContaining('Legislative'), findsNothing);
    expect(find.text('The answer arrives with the reveal.'), findsOneWidget);
  });

  testWidgets('lobby shows the joined-count from the fake api', (tester) async {
    final api = FakeLiveSessionApi(const LiveQuestionState(status: 'lobby'))
      ..participantCountValue = 4;
    final controller = LiveSessionController(api: api, args: _args);
    await controller.refresh();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          liveSessionApiProvider.overrideWithValue(api),
          liveSessionControllerProvider.overrideWith((ref, args) => controller),
        ],
        child: const MaterialApp(home: LiveSessionScreen(args: _args)),
      ),
    );
    // The lobby's initState schedules a post-frame fetch; give it a turn
    // of the event loop to land before asserting on it.
    await tester.pump();
    await tester.pump();

    expect(find.text('Waiting for your professor to start'), findsOneWidget);
    expect(find.text('4 in the lobby'), findsOneWidget);

    // Unmount before the test ends so the lobby's 5-second poll timer is
    // canceled cleanly rather than left pending.
    await tester.pumpWidget(const SizedBox());
  });

  group('sound and haptics', () {
    const light = 'HapticFeedbackType.lightImpact';
    const medium = 'HapticFeedbackType.mediumImpact';
    const heavy = 'HapticFeedbackType.heavyImpact';

    late List<String> haptics;
    late FakeSoundService sound;

    LiveQuestionState question({required Duration startedAgo}) =>
        LiveQuestionState.fromJson({
          'status': 'question',
          'index': 0,
          'total': 5,
          'question_seconds': 20,
          'started_at':
              DateTime.now().toUtc().subtract(startedAgo).toIso8601String(),
          'question': {
            'id': 'q-0',
            'stem': 'How many branches does the federal government have?',
            'options': [
              {'key': 'a', 'text': 'Two'},
              {'key': 'b', 'text': 'Three'},
            ],
          },
        });

    Future<LiveSessionController> mount(WidgetTester tester) async {
      final api = FakeLiveSessionApi(question(startedAgo: Duration.zero));
      final controller = LiveSessionController(api: api, args: _args);
      await controller.refresh();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            liveSessionApiProvider.overrideWithValue(api),
            liveSessionControllerProvider
                .overrideWith((ref, args) => controller),
            soundServiceProvider.overrideWithValue(sound),
          ],
          child: const MaterialApp(home: LiveSessionScreen(args: _args)),
        ),
      );
      await tester.pump();
      return controller;
    }

    setUp(() {
      haptics = [];
      sound = FakeSoundService();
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

    testWidgets('locking an answer is felt and makes no sound',
        (tester) async {
      await mount(tester);
      await tester.tap(find.text('Three'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(haptics, contains(medium));
      expect(sound.played, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('five seconds left with no answer gives one hurry cue',
        (tester) async {
      final controller = await mount(tester);
      expect(haptics, isEmpty);

      // The same question, now 16 of its 20 seconds gone.
      controller.applySnapshot(
        question(startedAgo: const Duration(seconds: 16)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(haptics, [light, light]);
      expect(sound.played, isEmpty, reason: 'a classroom stays quiet');

      // Later ticks on the same question do not repeat it.
      controller.applySnapshot(
        question(startedAgo: const Duration(seconds: 18)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(haptics, [light, light]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('no hurry cue once an answer is locked in', (tester) async {
      final controller = await mount(tester);
      await tester.tap(find.text('Three'));
      await tester.pump(const Duration(milliseconds: 200));
      haptics.clear();

      controller.applySnapshot(
        question(startedAgo: const Duration(seconds: 16)),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(haptics, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the session ending is marked once', (tester) async {
      final controller = await mount(tester);
      controller.applySnapshot(const LiveQuestionState(status: 'ended'));
      await tester.pump(const Duration(milliseconds: 300));
      // No standing for this student in the fake, so it is the neutral
      // "complete" rather than the podium milestone.
      expect(sound.played, [SoundEffect.complete]);
      expect(haptics, [heavy]);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
