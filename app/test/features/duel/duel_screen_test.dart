// Whole duels through the real screen, over the real bundled content.
//
// Unlike most widget tests these load the app's real typefaces, so a row
// that would overflow on a phone fails here.
//
// Set DUEL_SHOTS=<folder> to also write a picture of each stage.

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:politiface/app/leave_guard.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/app/theme/pf_theme.dart';
import 'package:politiface/core/audio/sound_service.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/sync/restore_service.dart';
import 'package:politiface/features/duel/application/duel_controller.dart';
import 'package:politiface/features/duel/application/duel_providers.dart';
import 'package:politiface/features/duel/data/duel_officials.dart';
import 'package:politiface/features/duel/data/duel_store.dart';
import 'package:politiface/features/duel/domain/duel_dealer.dart';
import 'package:politiface/features/duel/domain/duel_match.dart';
import 'package:politiface/features/duel/domain/duel_rules.dart';
import 'package:politiface/features/duel/domain/quill.dart';
import 'package:politiface/features/duel/presentation/duel_fight.dart';
import 'package:politiface/features/duel/presentation/duel_lobby.dart';
import 'package:politiface/features/duel/presentation/duel_results.dart';
import 'package:politiface/features/duel/presentation/duel_screen.dart';
import 'package:politiface/features/duel/presentation/duel_share_card.dart';
import 'package:politiface/features/duel/presentation/duel_versus.dart';
import 'package:politiface/features/session/data/yaml_seed_service.dart';
import 'package:politiface/features/shared/widgets/report_problem_button.dart';

import '../../helpers/fake_sound_service.dart';

final _shots = Platform.environment['DUEL_SHOTS'];

Future<void> _loadFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final family in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(family['family'] as String);
    for (final font in (family['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

class Rig {
  Rig(this.tester, this.db, this.name);

  final String name;

  final WidgetTester tester;
  final AppDatabase db;
  final sound = FakeSoundService();
  final _root = GlobalKey();
  var _shot = 0;

  Future<void> open({
    Size size = const Size(390, 844),
    double text = 1,
    bool still = false,
    bool voiceOver = false,
    bool dark = false,
    int seed = 4,
  }) async {
    tester.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2
      ..padding = FakeViewPadding(
        top: size.height > 800 ? 118 : 40,
        bottom: size.height > 800 ? 68 : 0,
      );
    tester.platformDispatcher
      ..textScaleFactorTestValue = text
      ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
        // What an iPhone really sets; disableAnimations stays false there.
        reduceMotion: still,
        accessibleNavigation: voiceOver,
      );
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () => context.push('/duel'),
              child: const Text('home'),
            ),
          ),
        ),
        GoRoute(path: '/duel', builder: (_, __) => const DuelScreen()),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _root,
        child: ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            soundServiceProvider.overrideWithValue(sound),
            duelRandomProvider.overrideWithValue(Random(seed)),
            duelClockProvider.overrideWithValue(tester.binding.clock.now),
            duelTodayProvider.overrideWithValue(() => duelOfficialsCheckedOn),
          ],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: dark ? buildDarkTheme() : buildLightTheme(),
            routerConfig: router,
          ),
        ),
      ),
    );
    await tester.tap(find.text('home'));
    await real();
    expect(find.byType(DuelLobby), findsOneWidget);
  }

  /// Lets real async work (database, assets) finish between frames.
  Future<void> real() async {
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (i > 8 && find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        return;
      }
    }
  }

  Future<void> tap(String label) async {
    final f = find.text(label);
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await tester.pump(const Duration(milliseconds: 60));
  }

  Future<void> begin() async {
    await tap('Start the duel');
    expect(find.byType(DuelVersus), findsOneWidget);
    await shot('versus');
    await wait(350);
    await tap('I am ready');
  }

  DuelController get duel =>
      tester.widget<DuelFight>(find.byType(DuelFight)).duel;

  bool get fighting => find.byType(DuelFight).evaluate().isNotEmpty;

  Future<void> wait(int ms) async {
    for (var left = ms; left > 0; left -= 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> untilQuestion() async {
    for (var i = 0; i < 400 && fighting && !duel.canAnswer; i++) {
      await wait(50);
    }
  }

  /// Plays to the end through taps, answering right when [right] says so.
  Future<void> play(
    bool Function(int n) right, {
    int thinkMs = 1500,
    Future<void> Function()? onStep,
  }) async {
    Object? answered;
    var n = 0;
    final seen = <String>{};
    var idle = 0;
    var lastState = '';
    while (fighting) {
      final d = duel;
      final state = '${d.match.round} ${d.label} ${d.card?.id} ${d.phase.name} '
          'beat ${d.beatNumber} pick ${d.yourPick} paused ${d.isPaused}';
      idle = state == lastState ? idle + 1 : 0;
      lastState = state;
      // The longest honest wait is a 40 second clock.
      if (idle > 900) fail('the duel is stuck at: $state');
      final key = '${d.phase.name}-${d.card?.format.name}-${d.kind.name}'
          '-${d.beat.runtimeType}-${d.solo?.name}';
      if (_shots != null && seen.add(key)) {
        await wait(250);
        await shot(key);
      }
      // The endless sign means "no clock", nothing else.
      expect(
        find.byIcon(Icons.all_inclusive_rounded).evaluate().isNotEmpty,
        d.pace == DuelPace.untimed,
        reason: state,
      );
      if (onStep != null) await onStep();
      if (!fighting) break;
      if (d.waitingForNext) {
        // On screen as it is, with nothing to scroll to.
        await wait(250);
        final screen = Offset.zero & tester.view.physicalSize / 2;
        final next = tester.getRect(find.text('Next'));
        expect(screen.contains(next.topLeft), isTrue, reason: '$next $state');
        expect(screen.contains(next.bottomRight), isTrue, reason: '$next');
        await tester.tap(find.text('Next'));
        await tester.pump(const Duration(milliseconds: 60));
      } else if (d.canDropGavel) {
        d.dropGavel();
        await tester.pump();
      } else if (d.canAnswer && !identical(answered, d.card)) {
        answered = d.card;
        await wait(thinkMs);
        if (!d.canAnswer) continue;
        final card = d.card!;
        final index = right(n++)
            ? card.answerIndex
            : (card.answerIndex + 1) % card.options.length;
        await tapAnswer(index);
      }
      await wait(50);
    }
    await wait(400);
    expect(find.byType(DuelResults), findsOneWidget);
  }

  void expectNoScrolling() {
    final position = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(DuelFight),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    expect(
      position.maxScrollExtent,
      // The padding under the last answer may go.
      lessThanOrEqualTo(16),
      reason: '${duel.card!.id} does not fit: ${duel.card!.stem}',
    );
  }

  Future<void> tapAnswer(int index) async {
    final answers = find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          (w.properties.label ?? '')
              .startsWith('${String.fromCharCode(65 + index)}, '),
    );
    expect(answers, findsOneWidget);
    await tester.ensureVisible(answers);
    await tester.pump();
    final size = tester.getSize(answers);
    expect(size.height, greaterThanOrEqualTo(56));
    await tester.tap(answers);
    await tester.pump();
    expect(duel.yourPick, index);
  }

  /// Lays the share card out at its real size; an overflow fails the test.
  Future<void> shareCard(DuelMatch match) async {
    await tester.pumpWidget(
      RepaintBoundary(
        key: _root,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Center(
            child: SizedBox(
              width: DuelShareCard.canvasWidth,
              height: DuelShareCard.canvasHeight,
              child: MediaQuery(
                data: const MediaQueryData(),
                child: DuelShareCard(match: match),
              ),
            ),
          ),
        ),
      ),
    );
    await shot('share');
  }

  Future<void> shot(String name) async {
    final dir = _shots;
    if (dir == null) return;
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
    });
    await tester.pump();
    final boundary =
        _root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final n = (_shot++).toString().padLeft(2, '0');
      File(
        '$dir/${this.name.replaceAll(RegExp('[^A-Za-z0-9]+'), '-')}/$n-$name.png',
      )
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }
}

void main() {
  late AppDatabase db;

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadFonts();
  });
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  void duelTest(String name, Future<void> Function(Rig rig) body) =>
      testWidgets(name, (tester) async {
        rootBundle.clear();
        await tester.runAsync(() => YamlSeedService(db).ensureSeeded());
        final rig = Rig(tester, db, name);
        try {
          await body(rig);
        } finally {
          // Closing the screen must end every timer. Then a real database
          // round trip flushes what it queued, so the teardown can close
          // the database (the smoke test does the same).
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(seconds: 1));
          await tester.runAsync(() => DuelStore(db).load());
        }
      });

  Future<DuelSave> saved(WidgetTester tester) async =>
      (await tester.runAsync(() => DuelStore(db).load()))!;

  duelTest('opening Duel sets up audio before loading its sounds', (rig) async {
    await rig.open();
    expect(rig.sound.setup, ['init', 'loadDuel']);
  });

  duelTest('a won duel, from lobby to review and back', (rig) async {
    await rig.open();
    await rig.shot('lobby');
    await rig.begin();
    await rig.play((n) => n % 6 != 5, thinkMs: 1200);
    expect(find.text('The floor is yours.'), findsOneWidget);
    await rig.shot('won');
    final match =
        rig.tester.widget<DuelResults>(find.byType(DuelResults)).match;
    final save = await saved(rig.tester);
    expect([save.fights, save.wins], [1, 1]);
    expect(save.recent, isNotEmpty);

    await rig.tester.tap(find.textContaining('Review questions'));
    await rig.real();
    expect(find.byType(DuelReview), findsOneWidget);
    expect(find.byType(ReportProblemButton), findsWidgets);
    await rig.shot('review');
    await rig.tester.tap(find.byType(BackButton));
    await rig.wait(400);
    await rig.tap('Rematch');
    expect(find.byType(DuelVersus), findsOneWidget);
    expect(rig.sound.played, contains(SoundEffect.duelWin));
    await rig.shareCard(match);
    expect(find.text('The floor is mine.'), findsOneWidget);
  });

  duelTest('a lost duel still ends kindly', (rig) async {
    await rig.open(seed: 9);
    await rig.begin();
    await rig.play((_) => false);
    expect(find.text('Floor lost.'), findsOneWidget);
    expect(find.text('Run it back'), findsOneWidget);
    await rig.shot('lost');
    final save = await saved(rig.tester);
    expect([save.fights, save.wins], [1, 0]);
    expect(rig.sound.played, isNot(contains(SoundEffect.duelWin)));
    final match =
        rig.tester.widget<DuelResults>(find.byType(DuelResults)).match;
    await rig.tap('Done');
    await rig.wait(600);
    expect(find.text('home'), findsOneWidget);
    await rig.shareCard(match);
    expect(find.text('Quill got me this time.'), findsOneWidget);
  });

  duelTest('never answering runs the clock out and finishes', (rig) async {
    await rig.open(seed: 2);
    await rig.begin();
    for (var i = 0; i < 12000 && rig.fighting; i++) {
      await rig.tester.pump(const Duration(milliseconds: 100));
    }
    await rig.wait(300);
    expect(find.text('Floor lost.'), findsOneWidget);
    expect(rig.sound.played, contains(SoundEffect.duelTime));
    expect(rig.sound.played, contains(SoundEffect.duelTick));
  });

  // Every phone shape, small to large, upright and sideways.
  for (final (name, size) in const [
    ('iPhone SE', Size(375, 667)),
    ('iPhone 17', Size(402, 874)),
    ('iPhone 17 Pro Max', Size(440, 956)),
    ('sideways', Size(844, 390)),
    ('sideways SE', Size(667, 375)),
    ('wide and square', Size(744, 800)),
  ]) {
    duelTest('fits on $name', (rig) async {
      await rig.open(size: size, seed: size.width.toInt());
      await rig.begin();
      await rig.untilQuestion();
      await rig.play(
        (n) => n % 3 != 2,
        thinkMs: 1000,
        onStep: () async {
          // Against the clock, every answer must be on screen at once.
          if (rig.fighting && rig.duel.canAnswer) rig.expectNoScrolling();
        },
      );
      await rig.shot('end');
    });
  }

  duelTest('every card in the pool fits every phone without scrolling',
      (rig) async {
    final tester = rig.tester;
    addTearDown(tester.view.reset);
    // All in real time: a future started in fake time would never finish.
    final pool = (await tester.runAsync(() async {
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          duelTodayProvider.overrideWithValue(() => duelOfficialsCheckedOn),
        ],
      );
      final sub = container.listen(duelPoolProvider, (_, __) {});
      final pool = await container.read(duelPoolProvider.future);
      sub.close();
      container.dispose();
      return pool;
    }))!;
    final dealer = DuelDealer(pool: pool, random: Random(1));
    final cards = [
      for (final _ in pool.exam) dealer.exam(),
      for (final _ in pool.people) ...[
        dealer.who(1),
        dealer.who(2),
        dealer.quick(),
      ],
      for (var i = 0; i < 12; i++) dealer.who(3),
    ];
    expect(cards.map((c) => c.id).toSet().length, greaterThan(120));

    final tooLong = <String>[];
    for (final (size, top, bottom) in const [
      (Size(375, 667), 20.0, 0.0),
      (Size(402, 874), 59.0, 34.0),
      (Size(667, 375), 0.0, 0.0),
      (Size(874, 402), 0.0, 21.0),
    ]) {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1
        ..padding = FakeViewPadding(top: top, bottom: bottom);
      for (final card in cards) {
        final duel = DuelController(
          dealer: dealer,
          pace: DuelPace.standard,
          profile: const QuillProfile(),
          random: Random(1),
          play: (_) {},
          announce: (_) {},
          onFinished: (_) {},
        )
          ..phase = DuelPhase.question
          ..card = card
          ..label = 'Quickfire 1 of 3';
        await tester.pumpWidget(
          MaterialApp(
            theme: buildLightTheme(),
            home: Scaffold(
              body: DuelFight(
                duel: duel,
                onLeave: () {},
                onSecondsLeft: (_) {},
              ),
            ),
          ),
        );
        final extent = tester
            .state<ScrollableState>(find.byType(Scrollable).last)
            .position
            .maxScrollExtent;
        if (extent > 16) {
          tooLong.add('${size.width}x${size.height} +$extent ${card.id}');
        }
        await tester.pumpWidget(const SizedBox.shrink());
        duel.dispose();
      }
    }
    expect(tooLong, isEmpty, reason: tooLong.join('\n'));
  });

  duelTest('a double tap on Start or Next does nothing extra', (rig) async {
    await rig.open(size: const Size(375, 667), seed: 8);
    await rig.tap('No clock');
    await rig.tap('Start the duel');
    await rig.tester.tap(find.text('I am ready'));
    await rig.tester.pump();
    expect(find.byType(DuelVersus), findsOneWidget);
    await rig.wait(350);
    await rig.tap('I am ready');
    await rig.untilQuestion();
    await rig.wait(400);
    await rig.tapAnswer(0);
    for (var i = 0; i < 200 && !rig.duel.waitingForNext; i++) {
      await rig.wait(50);
    }
    final first = rig.duel.card;
    await rig.tap('Next');
    await rig.wait(100);
    expect(rig.duel.card, isNot(same(first)));
    expect(rig.duel.canAnswer, isTrue);
    rig.duel.answer(0);
    expect(rig.duel.yourPick, isNull);
    await rig.wait(300);
    rig.duel.answer(0);
    expect(rig.duel.yourPick, 0);
  });

  for (final text in [1.35, 2.0, 3.1]) {
    duelTest('fits with text at ${text}x on a small phone', (rig) async {
      await rig.open(size: const Size(375, 667), text: text, seed: 21);
      await rig.shot('lobby');
      await rig.begin();
      expect(
        rig.duel.pace,
        text >= 1.6 ? DuelPace.untimed : DuelPace.standard,
      );
      await rig.play((n) => n.isEven, thinkMs: 800);
      await rig.shot('end');
    });
  }

  duelTest('Reduce Motion and the dark theme play through', (rig) async {
    await rig.open(still: true, dark: true, seed: 5);
    await rig.shot('lobby');
    await rig.begin();
    expect(
      MediaQuery.disableAnimationsOf(
        rig.tester.element(find.byType(DuelFight)),
      ),
      isTrue,
    );
    await rig.play((n) => n % 4 != 3, thinkMs: 900);
  });

  duelTest('VoiceOver gets no clock, no portraits and a Next button',
      (rig) async {
    final semantics = rig.tester.ensureSemantics();
    final said = <String>[];
    rig.tester.binding.defaultBinaryMessenger
        .setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (Object? m) async {
        final map = m as Map<Object?, Object?>?;
        if (map?['type'] == 'announce') {
          said.add('${(map!['data'] as Map<Object?, Object?>)['message']}');
        }
        return null;
      },
    );
    await rig.open(voiceOver: true, seed: 6);
    await rig.begin();
    expect(rig.duel.pace, DuelPace.untimed);
    var waited = false;
    await rig.play(
      (n) => n.isEven,
      onStep: () async {
        waited |= rig.duel.waitingForNext;
        expect(rig.duel.card?.photo, isNull);
        expect(rig.duel.card?.optionPhotos, isNull);
        expect(rig.duel.clock, isNull);
      },
    );
    expect(waited, isTrue);
    expect(said.where((s) => s.startsWith('Question 1 of 5.')), isNotEmpty);
    expect(said.where((s) => s.startsWith('Correct.')), isNotEmpty);
    expect(
      said.where((s) => s.startsWith('Not quite. The answer is')),
      isNotEmpty,
    );
    semantics.dispose();
  });

  duelTest('putting the app away freezes the fight and hides the question',
      (rig) async {
    await rig.open();
    await rig.begin();
    await rig.untilQuestion();
    await rig.wait(1000);
    final left = rig.duel.clockLeft!;
    rig.tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await rig.tester.pump();
    expect(find.text('Paused'), findsOneWidget);
    await rig.shot('paused');
    await rig.tester.pump(const Duration(minutes: 20));
    rig.tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await rig.wait(500);
    expect(find.text('Paused'), findsOneWidget, reason: 'waits for Resume');
    expect(rig.duel.clockLeft, left);
    expect(rig.duel.yourPick, isNull);
    rig.duel.answer(0);
    expect(rig.duel.yourPick, isNull, reason: 'no answering while paused');
    await rig.tap('Resume');
    expect(find.text('Paused'), findsNothing);
    await rig.play((_) => true);
  });

  duelTest('the back gesture pauses, and leaving does not count', (rig) async {
    await rig.open();
    await rig.begin();
    await rig.untilQuestion();
    await rig.tester.binding.handlePopRoute();
    await rig.tester.pump();
    expect(find.text('Paused'), findsOneWidget);
    await rig.tap('Leave duel');
    await rig.wait(400);
    expect(find.byType(DuelLobby), findsOneWidget);
    expect((await saved(rig.tester)).fights, 0);
    await rig.tester.binding.handlePopRoute();
    await rig.wait(600);
    expect(find.text('home'), findsOneWidget);
  });

  duelTest('a notification tap mid-fight asks before ending the duel',
      (rig) async {
    await rig.open();
    await rig.begin();
    await rig.untilQuestion();

    // Stay: the fight is kept, paused, and the tap goes nowhere.
    final stay = LeaveGuard.mayLeave();
    await rig.tester.pump();
    expect(find.text('Leave this duel?'), findsOneWidget);
    expect(rig.duel.isPaused, isTrue);
    await rig.tap('Stay');
    expect(await stay, isFalse);
    expect(find.byType(DuelFight), findsOneWidget);

    // Leave: the duel ends without counting and the tap may proceed.
    final leave = LeaveGuard.mayLeave();
    await rig.tester.pump();
    await rig.tap('Leave');
    expect(await leave, isTrue);
    await rig.wait(400);
    expect(find.byType(DuelLobby), findsOneWidget);
    expect((await saved(rig.tester)).fights, 0);

    // Outside a fight nothing is asked.
    expect(await LeaveGuard.mayLeave(), isTrue);
  });

  duelTest('tapping twice, or two answers at once, counts once', (rig) async {
    await rig.open();
    await rig.begin();
    await rig.untilQuestion();
    final d = rig.duel;
    await rig.wait(350);
    await rig.tapAnswer(1);
    d
      ..answer(2)
      ..answer(1);
    await rig.wait(1500);
    expect(d.yourPick, 1);
    expect(d.match.log, hasLength(1));
    d.answer(0);
    expect(d.yourPick, 1);
  });

  duelTest('leaving the screen mid-fight stops everything', (rig) async {
    await rig.open();
    await rig.begin();
    await rig.untilQuestion();
    GoRouter.of(rig.tester.element(find.byType(DuelFight))).go('/');
    await rig.wait(600);
    final heard = rig.sound.played.length;
    await rig.tester.pump(const Duration(minutes: 2));
    expect(rig.sound.played.length, heard);
    expect((await saved(rig.tester)).fights, 0);
  });

  duelTest('a duel writes nothing that reaches readiness, streak or a class',
      (rig) async {
    Future<List<Object?>> counts() async => (await rig.tester.runAsync(
          () async => [
            (await db.select(db.fcleAnswers).get()).length,
            (await db.select(db.outboxEvents).get()).length,
            (await db.select(db.reviewLogs).get()).length,
            (await db.select(db.completedRuns).get()).length,
            (await db.select(db.cardMemoryStates).get()).length,
            {
              for (final m in await db.select(db.appMeta).get())
                if (!m.key.startsWith('duel.')) m.key: m.value,
            }.toString(),
          ],
        ))!;
    final before = await counts();
    await rig.open();
    await rig.begin();
    await rig.play((n) => n.isEven);
    expect(await counts(), before);
    expect((await saved(rig.tester)).fights, 1);
    await rig.tester.runAsync(() => wipeLocalUserState(db));
    expect((await saved(rig.tester)).fights, 0, reason: 'cleared on sign-out');
  });

  duelTest('the chosen clock is remembered', (rig) async {
    await rig.open();
    await rig.tap('Double time');
    await rig.tester.pump();
    await rig.tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect((await saved(rig.tester)).pace, DuelPace.steady);
    await rig.begin();
    await rig.untilQuestion();
    expect(
      rig.duel.clock,
      Duration(seconds: rig.duel.card!.seconds * 2),
    );
  });
}
