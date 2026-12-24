import 'dart:math';

import 'package:politiface/features/duel/domain/duel_dealer.dart';
import 'package:politiface/features/duel/domain/duel_question.dart';
import 'package:politiface/features/fcle/domain/fcle_question.dart';

/// A bank of [n] simple exam questions. The right option says "Right".
List<FcleQuestion> examBank(int n, {int difficulty = 3}) => [
      for (var i = 0; i < n; i++)
        FcleQuestion(
          id: 'q$i',
          domain: FcleDomain.values[i % 4],
          stem: 'Question number $i about how the government works?',
          options: [
            FcleOption(key: 'a', text: 'Right $i'),
            FcleOption(key: 'b', text: 'Wrong one $i'),
            FcleOption(key: 'c', text: 'Wrong two $i'),
            FcleOption(key: 'd', text: 'Wrong three $i'),
          ],
          answerKey: 'a',
          explanation: 'Because of rule $i.',
          citation: 'https://example.gov/$i',
          difficulty: difficulty,
        ),
    ];

/// Officials with made-up names: [n] single offices plus [shared] people
/// who hold the same title.
List<DuelPerson> officials({int n = 12, int shared = 4}) => [
      for (var i = 0; i < n + shared; i++)
        DuelPerson(
          cardId: 'p$i',
          name: 'Person $i',
          title: i < n ? 'Secretary of Thing $i' : 'Associate Justice',
          photo: 'assets/portraits/p$i.jpg',
          gender: i.isEven ? 'female' : 'male',
          fact: 'Runs office $i.',
          source: 'https://example.gov/p$i',
        ),
    ];

DuelPool pool({int exam = 40, int people = 12, int shared = 4}) => DuelPool(
      questions: examBank(exam),
      people: people == 0 ? const [] : officials(n: people, shared: shared),
    );

DuelDealer dealer({
  int seed = 1,
  DuelPool? from,
  Set<String> recent = const {},
}) =>
    DuelDealer(pool: from ?? pool(), random: Random(seed), recent: recent);

/// A card with the answer at index 0.
DuelQuestion card({
  DuelFormat format = DuelFormat.exam,
  int difficulty = 2,
  int seconds = 10,
}) =>
    DuelQuestion(
      id: 'test',
      format: format,
      topic: 'Test',
      stem: 'Test?',
      options: format == DuelFormat.trueFalse
          ? const ['True', 'False']
          : const ['Right', 'Wrong', 'Also wrong', 'Wrong too'],
      answerIndex: 0,
      explanation: 'Because.',
      citation: 'https://example.gov',
      seconds: seconds,
      difficulty: difficulty,
    );
