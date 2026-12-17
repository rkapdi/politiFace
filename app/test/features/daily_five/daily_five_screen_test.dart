// Playing Today's 5 on screen: one try, saved answer by answer, graded by
// the server, and resumable.

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/app/router.dart';
import 'package:politiface/core/audio/sound_service.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/core/haptics/pf_haptics.dart';
import 'package:politiface/core/reports/content_report.dart';
import 'package:politiface/features/daily_five/application/daily_five_providers.dart';
import 'package:politiface/features/daily_five/data/daily_five_api.dart';
import 'package:politiface/features/daily_five/presentation/daily_five_result_screen.dart';
import 'package:politiface/features/daily_five/presentation/daily_five_screen.dart';
import 'package:politiface/features/fcle/application/fcle_providers.dart';
import 'package:politiface/features/fcle/data/question_bank_loader.dart';
import 'package:politiface/features/fcle/domain/fcle_question.dart';
import 'package:politiface/features/fcle/domain/server_ids.dart';
import 'package:politiface/features/shared/widgets/report_problem_button.dart';

import '../../helpers/fake_sound_service.dart';

const _day = '2031-03-03';

FcleQuestion _q(int i) => FcleQuestion(
      id: 'five-q$i',
      domain: FcleDomain.americanDemocracy,
      stem: 'Daily question $i?',
      options: const [
        FcleOption(key: 'a', text: 'Right answer'),
        FcleOption(key: 'b', text: 'Wrong answer'),
      ],
      answerKey: 'a',
      explanation: 'Because the Constitution says so.',
      citation: 'https://www.archives.gov/founding-docs',
      difficulty: 1,
    );

final _questions = [for (var i = 0; i < 5; i++) _q(i)];
String _id(int i) => serverUuidForQuestion('five-q$i');

DailyFiveState _state({Map<String, String>? graded}) => DailyFiveState(
      day: _day,
      closesAt: DateTime.utc(2031, 3, 4, 17),
      questionIds: [for (var i = 0; i < 5; i++) _id(i)],
      everyonePlayed: graded == null ? 7 : 8,
      me: graded == null
          ? null
          : DailyFiveResult(
              score: graded.values.where((k) => k == 'a').length,
              seconds: 42,
              answers: [
                for (var i = 0; i < 5; i++)
                  DailyFiveAnswer(
                    questionId: _id(i),
                    chosenKey: graded[_id(i)]!,
                    correct: graded[_id(i)] == 'a',
                  ),
              ],
            ),
    );

class _FakeApi implements DailyFiveApi {
  DailyFiveState current = _state();
  final submitted = <Map<String, String>>[];
  int failures = 0;

  @override
  Future<DailyFiveState> fetch({String? cohortId}) async => current;

  @override
  Future<DailyFiveState> submit({
    required String day,
    required Map<String, String> answers,
    required int seconds,
    String? cohortId,
  }) async {
    if (failures > 0) {
      failures--;
      throw Exception('offline');
    }
    submitted.add(Map.of(answers));
    // The first result stands, whatever is sent later.
    return current = current.played ? current : _state(graded: answers);
  }
}

void main() {
  late AppDatabase db;
  late _FakeApi api;

  setUp(() {
    PfHaptics.resetForTest();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    api = _FakeApi();
  });
  tearDown(() async => db.close());

  Future<void> settle(WidgetTester tester, [int rounds = 5]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> pump(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/five',
      routes: [
        GoRoute(path: '/', builder: (_, __) => const Text('TODAY')),
        GoRoute(path: '/five', builder: (_, __) => const DailyFiveScreen()),
        argsRoute<DailyFiveResultArgs>(
          path: '/five/result',
          fallback: '/',
          builder: (args) => DailyFiveResultScreen(args: args),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          soundServiceProvider.overrideWithValue(FakeSoundService()),
          dailyFiveApiProvider.overrideWithValue(api),
          questionBankProvider.overrideWith(
            (ref) => QuestionBank({FcleDomain.americanDemocracy: _questions}),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await settle(tester);
  }

  Future<void> answer(WidgetTester tester, String optionText) async {
    await tester.tap(find.text(optionText));
    await settle(tester, 3);
  }

  testWidgets('five answers, one send, then the result the server graded',
      (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await pump(tester);
      expect(find.text('Question 1 of 5'), findsOneWidget);
      expect(find.text('Daily question 0?'), findsOneWidget);

      for (var i = 0; i < 5; i++) {
        // Miss the third; get the rest.
        await answer(tester, i == 2 ? 'Wrong answer' : 'Right answer');
        // The verdict and explanation show after every answer, with a way
        // to report the question.
        expect(find.textContaining('Because the Constitution'), findsOneWidget);
        expect(find.byType(ReportProblemButton), findsOneWidget);
        await tester.tap(
          find.text(i == 4 ? 'See your result' : 'Next question'),
        );
        await settle(tester, 3);
      }

      expect(api.submitted, hasLength(1));
      expect(api.submitted.single, {
        for (var i = 0; i < 5; i++) _id(i): i == 2 ? 'b' : 'a',
      });
      expect(find.byType(DailyFiveResultScreen), findsOneWidget);
      expect(find.text('4 of 5'), findsOneWidget);
      expect(find.bySemanticsLabel('Question 3, missed'), findsOneWidget);
      expect(find.bySemanticsLabel('Question 1, correct'), findsOneWidget);
    } finally {
      semantics.dispose();
      await tester.runAsync(() => db.metaDao.get('flush'));
    }
  });

  testWidgets('an answer cannot be changed once given', (tester) async {
    try {
      await pump(tester);
      await answer(tester, 'Wrong answer');
      // The tiles no longer take taps.
      await tester.tap(find.text('Right answer'), warnIfMissed: false);
      await settle(tester, 2);
      final saved = await tester.runAsync(
        () => DailyFiveProgressStore(db.metaDao).load(_day),
      );
      expect(saved!.answers, {_id(0): 'b'});
    } finally {
      await tester.runAsync(() => db.metaDao.get('flush'));
    }
  });

  testWidgets('coming back resumes at the next unanswered question',
      (tester) async {
    try {
      await tester.runAsync(
        () => DailyFiveProgressStore(db.metaDao).save(
          const DailyFiveProgress(day: _day)
              .answered(_id(0), 'a', 12)
              .answered(_id(1), 'b', 20),
        ),
      );
      await pump(tester);
      expect(find.text('Question 3 of 5'), findsOneWidget);
      expect(find.text('Daily question 2?'), findsOneWidget);

      for (var i = 2; i < 5; i++) {
        await answer(tester, 'Right answer');
        await tester.tap(
          find.text(i == 4 ? 'See your result' : 'Next question'),
        );
        await settle(tester, 3);
      }
      // The two earlier answers went with the three new ones.
      expect(api.submitted.single[_id(0)], 'a');
      expect(api.submitted.single[_id(1)], 'b');
      expect(find.text('4 of 5'), findsOneWidget);
    } finally {
      await tester.runAsync(() => db.metaDao.get('flush'));
    }
  });

  testWidgets('a failed send keeps the answers and offers to try again',
      (tester) async {
    try {
      api.failures = 1;
      await tester.runAsync(
        () => DailyFiveProgressStore(db.metaDao).save(
          DailyFiveProgress(
            day: _day,
            answers: {for (var i = 0; i < 4; i++) _id(i): 'a'},
            seconds: 30,
          ),
        ),
      );
      await pump(tester);
      expect(find.text('Question 5 of 5'), findsOneWidget);
      await answer(tester, 'Right answer');
      await tester.tap(find.text('See your result'));
      await settle(tester, 3);

      expect(find.text('Your answers could not be sent'), findsOneWidget);
      expect(find.textContaining('will not be asked again'), findsOneWidget);
      expect(api.submitted, isEmpty);

      await tester.tap(find.text('Try again'));
      await settle(tester, 3);
      expect(api.submitted, hasLength(1));
      expect(find.text('5 of 5'), findsOneWidget);
    } finally {
      await tester.runAsync(() => db.metaDao.get('flush'));
    }
  });

  testWidgets('already played today: straight to the result', (tester) async {
    try {
      api.current = _state(
        graded: {for (var i = 0; i < 5; i++) _id(i): 'a'},
      );
      await pump(tester);
      expect(find.byType(DailyFiveResultScreen), findsOneWidget);
      expect(find.text('5 of 5'), findsOneWidget);
      expect(find.text('Question 1 of 5'), findsNothing);
    } finally {
      await tester.runAsync(() => db.metaDao.get('flush'));
    }
  });

  testWidgets('each answer in the result can be reported', (tester) async {
    try {
      api.current = _state(
        graded: {for (var i = 0; i < 5; i++) _id(i): i == 0 ? 'b' : 'a'},
      );
      await pump(tester);
      await tester.tap(find.text('Daily question 0?'));
      await settle(tester, 3);
      final flag = find.byType(ReportProblemButton);
      expect(flag, findsOneWidget);
      final target = tester.widget<ReportProblemButton>(flag).target;
      expect(target.type, ReportContentType.dailyFive);
      expect(target.id, _id(0));
      expect(target.surface, 'daily_five_result');
      expect(target.version, isNotNull);
      await tester.tap(flag);
      await settle(tester, 3);
      expect(find.text("What's wrong?"), findsOneWidget);
    } finally {
      await tester.runAsync(() => db.metaDao.get('flush'));
    }
  });

  testWidgets('without a server it says so and asks nothing', (tester) async {
    try {
      final router = GoRouter(
        initialLocation: '/five',
        routes: [
          GoRoute(path: '/', builder: (_, __) => const Text('TODAY')),
          GoRoute(path: '/five', builder: (_, __) => const DailyFiveScreen()),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            dailyFiveApiProvider.overrideWithValue(null),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await settle(tester);
      expect(
        find.text("Today's 5 is not available right now"),
        findsOneWidget,
      );
      expect(find.textContaining('Question'), findsNothing);
    } finally {
      await tester.runAsync(() => db.metaDao.get('flush'));
    }
  });
}
