import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/daily_five/application/daily_five_providers.dart';
import 'package:politiface/features/daily_five/data/daily_five_api.dart';
import 'package:politiface/features/daily_five/presentation/daily_five_result_screen.dart';
import 'package:politiface/features/fcle/domain/fcle_question.dart';
import 'package:politiface/features/fcle/domain/server_ids.dart';

FcleQuestion _q(int i) => FcleQuestion(
      id: 'five-q$i',
      domain: FcleDomain.americanDemocracy,
      stem: 'Question $i?',
      options: const [
        FcleOption(key: 'a', text: 'Right'),
        FcleOption(key: 'b', text: 'Wrong'),
      ],
      answerKey: 'a',
      explanation: 'Because.',
      citation: 'https://www.archives.gov/founding-docs',
      difficulty: 1,
    );

Map<String, dynamic> _payload({bool played = true, int? beat = 71}) => {
      'day': '2031-03-03',
      'closes_at': '2031-03-04T17:00:00Z',
      'question_ids': [for (var i = 0; i < 5; i++) 'id-$i'],
      'me': played
          ? {
              'score': 4,
              'seconds': 55,
              'answers': [
                for (var i = 0; i < 5; i++)
                  {'question_id': 'id-$i', 'chosen_key': 'a', 'correct': i != 2},
              ],
            }
          : null,
      'class': {
        'cohort_id': 'c1',
        'name': 'Civics Section A',
        'members': 31,
        'played': 18,
        'rank': played ? 3 : null,
        'top': [
          {'handle': 'tidalwren', 'avatar_id': 4, 'score': 5, 'seconds': 48, 'you': false},
          {'handle': 'marblefox', 'avatar_id': 9, 'score': 5, 'seconds': 70, 'you': false},
          {'handle': 'quietotter', 'avatar_id': 1, 'score': 4, 'seconds': 55, 'you': true},
        ],
      },
      'everyone': {'played': 240, 'scope': 'campus', 'beat_percent': beat},
    };

void main() {
  group('parseDailyFive', () {
    test('reads a played day', () {
      final s = parseDailyFive(_payload());
      expect(s.day, '2031-03-03');
      expect(s.closesAt, DateTime.utc(2031, 3, 4, 17));
      expect(s.questionIds, hasLength(5));
      expect(s.played, isTrue);
      expect(s.me!.score, 4);
      expect(s.me!.answers.map((a) => a.correct), [true, true, false, true, true]);
      expect(s.classInfo!.rank, 3);
      expect(s.classInfo!.top.last.you, isTrue);
      expect(s.everyonePlayed, 240);
      expect(s.campus, isTrue);
      expect(s.beatPercent, 71);
    });

    test('reads a day that has not been played, with no class', () {
      final s = parseDailyFive({..._payload(played: false, beat: null), 'class': null});
      expect(s.played, isFalse);
      expect(s.classInfo, isNull);
      expect(s.beatPercent, isNull);
    });

    test('refuses anything that is not five questions and a closing time',
        () {
      expect(() => parseDailyFive(null), throwsFormatException);
      expect(
        () => parseDailyFive({..._payload(), 'question_ids': ['only-one']}),
        throwsFormatException,
      );
      expect(
        () => parseDailyFive({..._payload(), 'closes_at': 'soon'}),
        throwsFormatException,
      );
    });
  });

  group('resolveDailyFive', () {
    final bank = [for (var i = 0; i < 8; i++) _q(i)];
    String id(int i) => serverUuidForQuestion('five-q$i');

    test('finds the bundled questions, in the server\'s order', () {
      final found = resolveDailyFive([id(6), id(1), id(4), id(0), id(7)], bank);
      expect(found!.map((q) => q.id),
          ['five-q6', 'five-q1', 'five-q4', 'five-q0', 'five-q7'],);
    });

    test('a question this build lacks means the five are not shown', () {
      expect(
        resolveDailyFive([id(0), id(1), id(2), id(3), 'not-in-this-build'], bank),
        isNull,
      );
    });
  });

  group('DailyFiveProgress', () {
    test('the first answer to a question stands', () {
      final p = const DailyFiveProgress(day: '2031-03-03')
          .answered('q1', 'b', 10)
          .answered('q1', 'a', 20)
          .answered('q2', 'a', 25);
      expect(p.answers, {'q1': 'b', 'q2': 'a'});
      expect(p.seconds, 25);
    });

    test('survives being saved and read back', () {
      final p = const DailyFiveProgress(day: '2031-03-03')
          .answered('q1', 'b', 10);
      final back = DailyFiveProgress.decode(p.encode(), '2031-03-03')!;
      expect(back.answers, {'q1': 'b'});
      expect(back.seconds, 10);
    });

    test('yesterday\'s answers are not today\'s', () {
      final p = const DailyFiveProgress(day: '2031-03-02')
          .answered('q1', 'b', 10);
      expect(DailyFiveProgress.decode(p.encode(), '2031-03-03'), isNull);
      expect(DailyFiveProgress.decode('not json', '2031-03-03'), isNull);
      expect(DailyFiveProgress.decode(null, '2031-03-03'), isNull);
    });
  });

  group('labels', () {
    test('closesInLabel', () {
      final closes = DateTime.utc(2031, 3, 4, 17);
      expect(closesInLabel(closes, DateTime.utc(2031, 3, 4, 11, 48)), '5h 12m');
      expect(closesInLabel(closes, DateTime.utc(2031, 3, 4, 14)), '3h');
      expect(closesInLabel(closes, DateTime.utc(2031, 3, 4, 16, 12)), '48m');
      expect(closesInLabel(closes, DateTime.utc(2031, 3, 4, 16, 59, 40)),
          'under a minute',);
    });

    test('ordinal', () {
      expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 23, 101, 111].map(ordinal), [
        '1st', '2nd', '3rd', '4th', '11th', '12th', '13th', //
        '21st', '22nd', '23rd', '101st', '111th',
      ]);
    });

    test('clockLabel', () {
      expect(clockLabel(55), '0:55');
      expect(clockLabel(70), '1:10');
      expect(clockLabel(0), '0:00');
    });

    test('nextFiveLabel says today or tomorrow, in the phone\'s time', () {
      final noon = DateTime(2031, 3, 4, 12);
      expect(nextFiveLabel(noon, DateTime(2031, 3, 3, 20)), 'tomorrow at noon');
      expect(nextFiveLabel(noon, DateTime(2031, 3, 4, 8)), 'today at noon');
      expect(
        nextFiveLabel(DateTime(2031, 3, 4, 9), DateTime(2031, 3, 3, 20)),
        'tomorrow at 9 AM',
      );
      expect(
        nextFiveLabel(DateTime(2031, 3, 4, 18, 30), DateTime(2031, 3, 4, 8)),
        'today at 6:30 PM',
      );
    });
  });

  group('what the result says', () {
    test('the comparison, by how much there is to compare', () {
      expect(comparisonHeadline(parseDailyFive(_payload())),
          'You beat 71% of your campus today',);
      expect(
        comparisonHeadline(
          parseDailyFive({
            ..._payload(),
            'everyone': {'played': 40, 'scope': 'everyone', 'beat_percent': 30},
          }),
        ),
        'You beat 30% of everyone who played today',
      );
      expect(
        comparisonHeadline(
          parseDailyFive({
            ..._payload(beat: null),
            'everyone': {'played': 3, 'scope': 'everyone', 'beat_percent': null},
          }),
        ),
        '2 other people have played today',
      );
      expect(
        comparisonHeadline(
          parseDailyFive({
            ..._payload(beat: null),
            'everyone': {'played': 1, 'scope': 'everyone', 'beat_percent': null},
          }),
        ),
        'You are the first to play today',
      );
    });

    test('the class line', () {
      expect(
        classLine(parseDailyFive(_payload()).classInfo!),
        '3rd of 18 in your class so far. 18 of 31 classmates have played.',
      );
    });

    test('what is shared names nobody', () {
      final text = shareText(parseDailyFive(_payload()).me!);
      expect(text, contains('4 of 5 in 0:55'));
      expect(text, contains('✓ ✓ ✗ ✓ ✓'));
      expect(text, isNot(contains('quietotter')));
    });
  });

  group('the Today card', () {
    final now = DateTime.utc(2031, 3, 4, 11, 48);

    test('before playing: who has played, and when it closes', () {
      final copy = DailyFiveCardCopy.of(
        parseDailyFive(_payload(played: false, beat: null)),
        answered: 0,
        now: now,
      );
      expect(copy.closes, 'Closes in 5h 12m');
      expect(copy.detail,
          'Everyone gets the same five. 18 of 31 classmates have played.',);
      expect(copy.action, "Play today's 5");
    });

    test('with no class it counts everyone', () {
      final copy = DailyFiveCardCopy.of(
        parseDailyFive({..._payload(played: false, beat: null), 'class': null}),
        answered: 0,
        now: now,
      );
      expect(copy.detail,
          'Everyone gets the same five. 240 people have played today.',);
    });

    test('half-way through it says the answers are kept', () {
      final copy = DailyFiveCardCopy.of(
        parseDailyFive(_payload(played: false, beat: null)),
        answered: 2,
        now: now,
      );
      expect(copy.detail, contains('You have answered 2 of 5'));
      expect(copy.action, "Finish today's 5");
    });

    test('after playing: one line of how it went', () {
      expect(dailyFiveSummaryLine(parseDailyFive(_payload())),
          '3rd of 18 in your class so far',);
      expect(
        dailyFiveSummaryLine(parseDailyFive({..._payload(), 'class': null})),
        'You beat 71% of your campus',
      );
    });
  });
}
