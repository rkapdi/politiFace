// Plays whole duels in the real app on a simulator: real sounds, real
// timers, real portraits. Nothing is faked and nothing is sent anywhere.
//
//   flutter test integration_test/duel_flow_test.dart -d <simulator>
//
// Prints `QA_SHOT <name>` at each stage, for a host script that takes
// pictures, and reports how smoothly the fight drew.

import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/features/duel/application/duel_controller.dart';
import 'package:politiface/features/duel/domain/duel_rules.dart';
import 'package:politiface/features/duel/presentation/duel_fight.dart';
import 'package:politiface/features/duel/presentation/duel_results.dart';
import 'package:politiface/features/duel/presentation/duel_versus.dart';
import 'package:politiface/features/onboarding/presentation/onboarding_screen.dart';
import 'package:politiface/main.dart' as app;

const _duels = int.fromEnvironment('DUELS', defaultValue: 2);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets(
    'duels against Quill, start to finish',
    (tester) async {
      final db = AppDatabase();
      await db.metaDao.set(OnboardingScreen.doneFlagKey, '1');
      await db.close();

      Future<void> wait(int ms) =>
          Future<void>.delayed(Duration(milliseconds: ms));
      Future<void> until(bool Function() ready, String what) async {
        for (var i = 0; i < 300; i++) {
          if (ready()) return;
          await wait(100);
        }
        // ignore: avoid_print
        print('QA_SHOT stuck');
        await wait(2000);
        fail('timed out waiting for $what');
      }

      final seen = <String>{};
      Future<void> shot(String name) async {
        if (!seen.add(name)) return;
        // ignore: avoid_print
        print('QA_SHOT $name');
        await wait(250);
      }

      await app.main();
      await until(() => find.text('Learn').evaluate().isNotEmpty, 'the tabs');
      // A first launch shows the guided tour over the tabs.
      await wait(2500);
      if (find.text('Skip').evaluate().isNotEmpty) {
        await tester.tap(find.text('Skip'));
        await wait(800);
      }
      await tester.tap(find.text('Learn').last);
      await until(
          () => find.text('Duel').evaluate().isNotEmpty, 'the Duel row');
      await wait(800);
      await shot('learn');
      await tester.tap(find.text('Duel'));
      await until(
        () => find.text('Start the duel').evaluate().isNotEmpty,
        'the lobby',
      );
      await wait(600);
      await shot('lobby');
      await tester.tap(find.text('Start the duel'));

      final frames = <FrameTiming>[];
      SchedulerBinding.instance.addTimingsCallback(frames.addAll);
      final random = Random(12);
      for (var n = 0; n < _duels; n++) {
        await until(
          () => find.byType(DuelVersus).evaluate().isNotEmpty,
          'the versus screen',
        );
        await wait(400);
        await shot('versus');
        await tester.tap(find.text('I am ready'));
        await wait(300);
        Object? answered;
        final started = DateTime.now();
        while (find.byType(DuelFight).evaluate().isNotEmpty) {
          if (DateTime.now().difference(started) > const Duration(minutes: 8)) {
            fail('the duel never ended');
          }
          final duel = tester.widget<DuelFight>(find.byType(DuelFight)).duel;
          final card = duel.card;
          await shot(
            '${duel.phase.name}-${duel.kind.name}-'
            '${card?.format.name}-${duel.beat?.runtimeType}',
          );
          if (duel.isPaused) {
            // The host script put the app away and brought it back.
            await until(
              () =>
                  SchedulerBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed,
              'the app to come back',
            );
            await wait(800);
            final left = duel.clockLeft;
            await shot('paused');
            await wait(1500);
            expect(duel.clockLeft, left, reason: 'the clock ran while paused');
            // ignore: avoid_print
            print('QA_PAUSED clock held at $left');
            await tester.tap(find.text('Resume'));
            await wait(300);
          }
          if (duel.canDropGavel) duel.dropGavel();
          if (duel.phase == DuelPhase.question &&
              duel.canAnswer &&
              !identical(card, answered)) {
            answered = card;
            await wait(500 + random.nextInt(2500));
            final right = random.nextDouble() < 0.75;
            final index = right
                ? card!.answerIndex
                : (card!.answerIndex + 1) % card.options.length;
            final tile = find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  (w.properties.label ?? '')
                      .startsWith('${String.fromCharCode(65 + index)}, '),
            );
            if (duel.canAnswer) await tester.tap(tile);
          }
          await wait(50);
        }
        await wait(700);
        expect(find.byType(DuelResults), findsOneWidget);
        final match =
            tester.widget<DuelResults>(find.byType(DuelResults)).match;
        final won = match.winner == DuelSide.you;
        await shot(won ? 'won' : 'lost');
        // ignore: avoid_print
        print('QA_DUEL ${won ? 'won' : 'lost'} in '
            '${DateTime.now().difference(started).inSeconds}s, '
            '${match.rounds.length} rounds, ${match.log.length} cards');
        if (n < _duels - 1) {
          await tester.tap(find.text(won ? 'Rematch' : 'Run it back'));
        }
      }
      SchedulerBinding.instance.removeTimingsCallback(frames.addAll);
      final build = [
        for (final f in frames) f.buildDuration.inMicroseconds / 1000,
      ]..sort();
      // ignore: avoid_print
      print('QA_FRAMES ${build.length}, build p50 '
          '${build[build.length ~/ 2].toStringAsFixed(1)} ms, p99 '
          '${build[build.length * 99 ~/ 100].toStringAsFixed(1)} ms (debug)');
      expect(binding.takeException(), isNull);
    },
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
