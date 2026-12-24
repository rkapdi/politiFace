// What a duel may be dealt, checked against the real bundled content.

import 'dart:math';

import 'package:drift/native.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/app/providers.dart';
import 'package:politiface/core/database/drift/app_database.dart';
import 'package:politiface/features/duel/application/duel_providers.dart';
import 'package:politiface/features/duel/data/duel_officials.dart';
import 'package:politiface/features/duel/domain/duel_dealer.dart';
import 'package:politiface/features/duel/domain/duel_question.dart';
import 'package:politiface/features/fcle/application/fcle_providers.dart';
import 'package:politiface/features/fcle/domain/fcle_question.dart';
import 'package:politiface/features/fcle/domain/server_ids.dart';
import 'package:politiface/features/session/data/yaml_seed_service.dart';

import 'duel_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('real content', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await YamlSeedService(db).ensureSeeded();
    });
    tearDown(() => db.close());

    Future<DuelPool> realPool({
      DateTime? today,
      Set<String> locked = const {},
    }) async {
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          lockedQuestionIdsProvider.overrideWith((ref) async => locked),
          duelTodayProvider
              .overrideWithValue(() => today ?? duelOfficialsCheckedOn),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(duelPoolProvider, (_, __) {});
      addTearDown(sub.close);
      return container.read(duelPoolProvider.future);
    }

    test('every listed official is in the decks with a real portrait',
        () async {
      final pool = await realPool();
      expect(
        pool.people.map((p) => p.cardId).toSet(),
        duelOfficialCardIds.toSet(),
      );
      for (final p in pool.people) {
        expect((await rootBundle.load(p.photo)).lengthInBytes, isPositive);
      }
      expect(pool.isPlayable, isTrue);
    });

    test('officials whose deck card is out of date are never dealt', () async {
      final names = (await realPool()).people.map((p) => p.name).toSet();
      for (final gone in [
        'Pam Bondi',
        'Kristi Noem',
        'Lori Chavez-DeRemer',
        'Susie Wiles',
        'Mike Waltz',
        'Karoline Leavitt',
      ]) {
        expect(names, isNot(contains(gone)));
      }
    });

    test('past its date the officials list is dropped, and duels still work',
        () async {
      final last = await realPool(today: duelOfficialsGoodUntil);
      expect(last.hasPeople, isTrue);
      final after = await realPool(
        today: duelOfficialsGoodUntil.add(const Duration(days: 1)),
      );
      expect(after.people, isEmpty);
      final d = dealer(from: after);
      for (var round = 1; round <= 3; round++) {
        for (var slot = 0; slot < DuelDealer.slots; slot++) {
          for (final q in d.slot(slot, round: round)) {
            expect(q.format, DuelFormat.exam);
          }
        }
      }
    });

    test('a question a class holds back never reaches a duel', () async {
      final open = await realPool();
      final held = open.exam.first.id;
      final pool = await realPool(locked: {serverUuidForQuestion(held)});
      expect(pool.exam.map((q) => q.id), isNot(contains(held)));
      expect(pool.exam.length, open.exam.length - 1);
    });

    test('hard subjects are left to practice', () async {
      final banned = RegExp(
        'slave|segregat|plessy|dred scott|korematsu|abortion|racial|internment',
        caseSensitive: false,
      );
      for (final q in (await realPool()).exam) {
        final text =
            [q.stem, q.explanation, ...q.options.map((o) => o.text)].join(' ');
        expect(banned.hasMatch(text), isFalse, reason: q.id);
      }
    });

    test('no question gives away another in the same duel', () async {
      final pool = await realPool();
      final ids = {for (final q in pool.exam) q.id};
      for (final group in duelGiveaways) {
        // A renamed question would quietly fall off the list.
        expect(ids, containsAll(group));
      }
      for (var seed = 0; seed < 300; seed++) {
        final d = dealer(seed: seed, from: pool);
        // The longest duel there is: 9 questions and 6 Gavels.
        final dealt = {
          for (var i = 0; i < 15; i++) d.exam(hard: i % 5 > 2).exam!.id,
        };
        expect(dealt, hasLength(15));
        for (final group in duelGiveaways) {
          expect(dealt.intersection(group).length, lessThan(2));
        }
      }
    });

    test('an explanation that names a letter keeps the printed order',
        () async {
      final named = (await realPool())
          .exam
          .where((q) => q.id == 'landmark-texas-johnson-flag-07');
      expect(named.single.explanation, contains('Option a'));
      for (var seed = 0; seed < 20; seed++) {
        final d = DuelDealer(
          pool: DuelPool(questions: named, people: const []),
          random: Random(seed),
        );
        expect(
          d.exam().options,
          [for (final o in named.single.options) o.text],
        );
      }
    });

    test('segregation never turns up, not even as a wrong answer', () async {
      for (final q in (await realPool()).exam) {
        final text = [q.stem, for (final o in q.options) o.text].join(' ');
        expect(
          text,
          isNot(matches(
              RegExp('separate but equal|native', caseSensitive: false))),
          reason: q.id,
        );
      }
    });

    test('a thousand dealt cards are all sound', () async {
      final pool = await realPool();
      for (var seed = 0; seed < 60; seed++) {
        final d = dealer(seed: seed, from: pool);
        for (var round = 1; round <= 3; round++) {
          for (var slot = 0; slot < DuelDealer.slots; slot++) {
            for (final q in d.slot(slot, round: round)) {
              _sound(q, pool);
            }
          }
        }
        _sound(d.exam(hard: true), pool);
      }
    });
  });

  test('nothing repeats within a duel', () {
    final d = dealer();
    for (var round = 1; round <= 3; round++) {
      for (var slot = 0; slot < DuelDealer.slots; slot++) {
        d.slot(slot, round: round);
      }
    }
    final ids = d.dealt;
    expect(ids.toSet().length, ids.length);
    // 3 exam, 1 who and 3 quick cards a round.
    expect(ids, hasLength(21));
  });

  test('nobody is asked about twice in a duel', () {
    for (var seed = 0; seed < 40; seed++) {
      final d = dealer(seed: seed, from: pool(people: 14));
      final asked = [
        for (var round = 1; round <= 3; round++)
          for (final slot in [1, DuelDealer.quickfireSlot])
            for (final q in d.slot(slot, round: round)) q.cardId,
      ];
      expect(asked, hasLength(12));
      expect(asked.toSet(), hasLength(12), reason: 'seed $seed: $asked');
    }
  });

  test('recent cards come back only when the rest are used up', () {
    final p = pool(exam: 12);
    final recent = {for (var i = 0; i < 10; i++) 'exam:q$i'};
    final d = dealer(from: p, recent: recent);
    expect({d.exam().id, d.exam().id}, {'exam:q10', 'exam:q11'});
    expect(recent, contains(d.exam().id));
  });

  test('an exhausted pool starts over instead of failing', () {
    final d = dealer(from: pool(exam: 12));
    for (var i = 0; i < 40; i++) {
      d.exam();
    }
  });

  test('the right answer is not always in the same place', () {
    final d = dealer(from: pool(exam: 60));
    final places = {for (var i = 0; i < 60; i++) d.exam().answerIndex};
    expect(places, {0, 1, 2, 3});
  });

  test('a hard card is one of difficulty 3 or more while any is left', () {
    final bank = [
      ...examBank(20, difficulty: 2),
      ...examBank(23).skip(20),
    ];
    final d = dealer(from: DuelPool(questions: bank, people: const []));
    expect([for (var i = 0; i < 3; i++) d.exam(hard: true).difficulty], [3, 3, 3]);
    expect(d.exam(hard: true).difficulty, 2);
  });

  test('options that depend on their order keep it', () {
    final q = examBank(1).first;
    for (var seed = 0; seed < 20; seed++) {
      final d = DuelDealer(
        pool: DuelPool(questions: [_withLastOption(q)], people: const []),
        random: Random(seed),
      );
      expect(d.exam().options.last, 'All of them');
    }
  });

  test('without portraits (VoiceOver) every who card is a name card', () {
    final d = DuelDealer(
      pool: pool(),
      random: Random(3),
      facesAllowed: false,
    );
    for (var round = 1; round <= 3; round++) {
      final q = d.who(round);
      expect(q.format, DuelFormat.nameToRole);
      expect(q.photo, isNull);
      expect(q.optionPhotos, isNull);
    }
  });
}

void _sound(DuelQuestion q, DuelPool pool) {
  final why = '${q.id}: ${q.stem} ${q.options}';
  expect(q.answerIndex, inInclusiveRange(0, q.options.length - 1), reason: why);
  expect(q.options.toSet().length, q.options.length, reason: why);
  expect(q.options.length, q.isQuick ? 2 : 4, reason: why);
  expect(q.seconds, inInclusiveRange(6, 20));
  expect(q.explanation, isNotEmpty);
  expect(q.citation, startsWith('http'), reason: why);
  expect(q.explanation, isNot(contains('—')), reason: why);
  if (q.format != DuelFormat.exam) {
    expect(q.explanation, isNot(matches('Republican|Democrat')), reason: why);
  }
  final holder = pool.people.where((p) => p.cardId == q.cardId).firstOrNull;
  String? titleOf(String name) =>
      pool.people.where((p) => p.name == name).firstOrNull?.title;
  switch (q.format) {
    case DuelFormat.faceToName:
      expect(q.photo, holder!.photo);
      expect(q.answer, holder.name);
    case DuelFormat.nameToRole:
      expect(q.answer, holder!.title);
    case DuelFormat.roleToFace:
      expect(q.answer, holder!.name);
      expect(q.optionPhotos, hasLength(4));
      // Exactly one person on the card holds the job.
      expect(
        q.options.where((n) => titleOf(n) == holder.title),
        hasLength(1),
        reason: why,
      );
    case DuelFormat.trueFalse:
      // The whole title: "Vice President of the United States" also contains
      // "President of the United States".
      final says = RegExp(' is (the |an? )${RegExp.escape(holder!.title)}\\.\$')
          .hasMatch(q.stem);
      expect(says, q.answerIndex == 0, reason: why);
    case DuelFormat.exam:
      final text =
          q.exam!.options.firstWhere((o) => o.key == q.exam!.answerKey).text;
      expect(q.answer, text, reason: why);
  }
}

FcleQuestion _withLastOption(FcleQuestion q) => FcleQuestion(
      id: q.id,
      domain: q.domain,
      stem: q.stem,
      options: [
        ...q.options.take(3),
        const FcleOption(key: 'd', text: 'All of them'),
      ],
      answerKey: q.answerKey,
      explanation: q.explanation,
      citation: q.citation,
      difficulty: q.difficulty,
    );
