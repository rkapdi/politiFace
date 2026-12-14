// The diagnostic cold open (Move 1): value first, 5 quick questions that
// cannot be skipped, no account ask, and answers feed the readiness log.

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/core/audio/sound_service.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/features/fcle/application/fcle_providers.dart';
import 'package:politiface/features/fcle/data/question_bank_loader.dart';
import 'package:politiface/features/fcle/domain/fcle_question.dart';
import 'package:politiface/features/onboarding/presentation/onboarding_screen.dart';

import '../../helpers/fake_sound_service.dart';

/// A tiny deterministic bank: 3 questions per domain, first option is
/// always correct, so the walker below has stable targets.
QuestionBank fakeBank() => QuestionBank({
      for (final d in FcleDomain.values)
        d: [
          for (var i = 0; i < 3; i++)
            FcleQuestion(
              id: '${d.code}-q$i',
              domain: d,
              stem: 'Question $i about ${d.label}?',
              options: const [
                FcleOption(key: 'a', text: 'Right answer'),
                FcleOption(key: 'b', text: 'Wrong answer'),
              ],
              answerKey: 'a',
              explanation: 'Because the Constitution says so.',
              citation: 'U.S. Const. art. I',
              difficulty: 1,
            ),
        ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Widget host({
    String start = '/onboarding',
    bool needsAccount = false,
    SoundService? sound,
  }) =>
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          questionBankProvider.overrideWith((ref) => fakeBank()),
          onboardingNeedsAccountProvider.overrideWithValue(needsAccount),
          if (sound != null) soundServiceProvider.overrideWithValue(sound),
        ],
        child: MaterialApp.router(
          routerConfig: GoRouter(
            initialLocation: start,
            routes: [
              GoRoute(
                path: '/onboarding',
                builder: (_, __) => const OnboardingScreen(),
              ),
              GoRoute(
                path: '/',
                builder: (_, __) => const Scaffold(body: Text('HOME')),
              ),
              GoRoute(
                path: '/leaderboard',
                builder: (_, __) => const Scaffold(body: Text('CLASS')),
              ),
            ],
          ),
        ),
      );

  testWidgets('cold open leads with the question, no signup wall anywhere',
      (tester) async {
    await tester.pumpWidget(host());
    expect(find.text('Could you pass the FCLE right now?'), findsOneWidget);
    expect(find.textContaining('Sign in'), findsNothing);
    expect(find.text('Start the diagnostic'), findsOneWidget);
    expect(find.textContaining('5 quick questions'), findsOneWidget);
    expect(find.textContaining('NO ACCOUNT NEEDED'), findsNothing);
  });

  testWidgets('the diagnostic cannot be skipped, before or during',
      (tester) async {
    await tester.pumpWidget(host());
    expect(find.text('SKIP'), findsNothing);
    expect(find.textContaining('Explore on my own'), findsNothing);
    expect(find.textContaining('EXPLORE ON MY OWN'), findsNothing);

    await tester.tap(find.text('Start the diagnostic'));
    for (var f = 0; f < 6; f++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('The diagnostic'), findsOneWidget);
    expect(find.text('1 of 5'), findsOneWidget);
    expect(find.text('SKIP'), findsNothing);
    // A real database round trip flushes the work the screen queued, so
    // teardown can close the database (same as the test below).
    await tester.runAsync(
      () => db.metaDao.get(OnboardingScreen.doneFlagKey),
    );
  });

  testWidgets(
      'starting the diagnostic shows a question; answering logs it '
      'and reveals the citation', (tester) async {
    await tester.pumpWidget(host());
    await tester.tap(find.text('Start the diagnostic'));
    for (var f = 0; f < 6; f++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('The diagnostic'), findsOneWidget);
    expect(find.byKey(const Key('diag-opt-0')), findsOneWidget);

    await tester.tap(find.byKey(const Key('diag-opt-0')));
    // Real loop so the drift insert inside the answer handler lands.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    for (var f = 0; f < 4; f++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Next'), findsOneWidget);
    expect(find.textContaining('Source:'), findsOneWidget);

    // The diagnostic feeds the same local log that powers readiness.
    final counts = await tester.runAsync(() async {
      var total = 0;
      for (final code in [
        'american_democracy',
        'us_constitution',
        'founding_documents',
        'landmark_impact',
      ]) {
        total += await db.fcleAnswersDao.answerCount(code);
      }
      return total;
    });
    expect(counts, 1);
  });

  testWidgets('answering plays the correct/incorrect sound effect',
      (tester) async {
    final sound = FakeSoundService();
    await tester.pumpWidget(host(sound: sound));
    await tester.tap(find.text('Start the diagnostic'));
    for (var f = 0; f < 6; f++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // fakeBank's first option is always the answer key, so diag-opt-0 is
    // the correct choice here.
    await tester.tap(find.byKey(const Key('diag-opt-0')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    for (var f = 0; f < 4; f++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(sound.played, [SoundEffect.correct]);
    await tester.runAsync(
      () => db.metaDao.get(OnboardingScreen.doneFlagKey),
    );
  });

  Future<void> finishDiagnostic(WidgetTester tester) async {
    await tester.tap(find.text('Start the diagnostic'));
    for (var f = 0; f < 6; f++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byKey(const Key('diag-opt-0')));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      for (var f = 0; f < 3; f++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text(i == 4 ? 'See your result' : 'Next'));
      // The last tap lands on the result view, whose score is a
      // CountUpText (700ms default); pump past that so the final text is
      // on screen before assertions run.
      final postTaps = i == 4 ? 8 : 3;
      for (var f = 0; f < postTaps; f++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  testWidgets(
      'signed out: the score shows first, then account creation is the only '
      'way forward', (tester) async {
    await tester.pumpWidget(host(needsAccount: true));
    await finishDiagnostic(tester);
    expect(find.text('5 of 5'), findsOneWidget);
    // 5 answers are below the projection threshold: progress, not a range.
    expect(find.textContaining('3 more questions'), findsOneWidget);
    expect(find.textContaining('Projected on the real exam'), findsNothing);
    expect(find.text('Start studying'), findsNothing);
    expect(find.text('I have a class code'), findsNothing);

    await tester.tap(find.text('Create your account'));
    for (var f = 0; f < 3; f++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Create your account'), findsOneWidget);
    expect(find.text('SKIP'), findsNothing);
    expect(find.textContaining('Not now'), findsNothing);
    expect(find.text('HOME'), findsNothing);
    await tester.runAsync(
      () => db.metaDao.get(OnboardingScreen.doneFlagKey),
    );
  });

  testWidgets('already signed in: straight to the plan, no account step',
      (tester) async {
    await tester.pumpWidget(host());
    await finishDiagnostic(tester);
    expect(find.text('5 of 5'), findsOneWidget);
    expect(find.text('Start studying'), findsOneWidget);
    expect(find.text('Create your account'), findsNothing);
    await tester.runAsync(
      () => db.metaDao.get(OnboardingScreen.doneFlagKey),
    );
  });
}
