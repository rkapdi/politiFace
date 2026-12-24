import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/duel/domain/duel_match.dart';
import 'package:politiface/features/duel/domain/duel_question.dart';
import 'package:politiface/features/duel/domain/duel_rules.dart';

import 'duel_fixtures.dart';

DuelAnswer right(double used) => DuelAnswer(index: 0, used: used);
DuelAnswer wrong([double used = 0.5]) => DuelAnswer(index: 1, used: used);

DuelMatch open([DuelPace pace = DuelPace.standard]) =>
    DuelMatch(pace: pace)..beginRound();

void main() {
  group('damage', () {
    int hit(double used, {int chain = 1, bool quick = false, DuelPace? pace}) =>
        DuelRules.damage(
          used: used,
          chain: chain,
          quick: quick,
          pace: pace ?? DuelPace.standard,
        );

    test('speed adds up to 10 on a question and 5 on a quick card', () {
      expect([hit(0), hit(0.5), hit(1)], [26, 21, 16]);
      expect([hit(0, quick: true), hit(1, quick: true)], [13, 8]);
    });

    test('a chain adds 3 a step, up to 9', () {
      expect(
        [for (var c = 1; c <= 6; c++) hit(1, chain: c)],
        [16, 19, 22, 25, 25, 25],
      );
    });

    test('the grade changes just after 40 and 75 percent of the clock', () {
      DuelGrade grade(double used) =>
          DuelRules.grade(used: used, pace: DuelPace.standard);
      expect([grade(0.40), grade(0.41)], [DuelGrade.snap, DuelGrade.point]);
      expect([grade(0.75), grade(0.76)], [DuelGrade.point, DuelGrade.late]);
    });

    test('with double time or no clock, speed never counts', () {
      for (final pace in [DuelPace.steady, DuelPace.untimed]) {
        expect(hit(0, pace: pace), hit(1, pace: pace));
        expect(DuelRules.grade(used: 0, pace: pace), DuelGrade.point);
      }
    });
  });

  group('a card', () {
    test('the faster right answer lands first', () {
      final beats = open().resolve(card(), you: right(0.6), quill: right(0.2));
      expect(beats.map((b) => b.side), [DuelSide.quill, DuelSide.you]);
      final tied = open().resolve(card(), you: right(0.5), quill: right(0.5));
      expect(tied.first.side, DuelSide.you);
    });

    test('slower never means floored when speed does not count', () {
      for (final pace in [DuelPace.steady, DuelPace.untimed]) {
        final m = open(pace);
        final beats = m.resolve(card(), you: right(0.9), quill: right(0.1));
        expect(beats.map((b) => b.side), [DuelSide.you, DuelSide.quill]);
      }
    });

    test('a floored fighter never gets the slower hit in', () {
      final m = open();
      while (m.vitals(DuelSide.quill).standing > 26) {
        m.resolve(card(), you: right(0), quill: wrong());
      }
      final before = m.vitals(DuelSide.you).standing;
      final beats = m.resolve(card(), you: right(0), quill: right(0.9));
      expect(beats, hasLength(1));
      expect((beats.single as DuelHit).floors, isTrue);
      expect(m.vitals(DuelSide.you).standing, before);
      expect(m.vitals(DuelSide.quill).standing, 0);
    });

    test('a miss costs the chain, not Standing', () {
      final m = open()
        ..resolve(card(), you: right(0), quill: wrong())
        ..resolve(card(), you: right(0), quill: wrong());
      expect(m.vitals(DuelSide.you).chain, 2);
      final beats = m.resolve(card(), you: wrong(), quill: null);
      expect(
        beats.cast<DuelMiss>().map((b) => b.kind),
        [DuelMissKind.chainBroken, DuelMissKind.outOfTime],
      );
      expect(m.vitals(DuelSide.you).chain, 0);
      expect(m.vitals(DuelSide.you).standing, 100);
    });

    test('each beat carries the numbers as they stood right then', () {
      final beats = open().resolve(card(), you: right(0), quill: right(1));
      expect(beats[0].quill.standing, 74);
      expect(beats[0].you.standing, 100);
      expect(beats[1].you.standing, 84);
    });
  });

  group('the Gavel', () {
    DuelMatch full() {
      final m = open();
      while (!m.gavelReady(DuelSide.you)) {
        m.resolve(
          card(format: DuelFormat.trueFalse),
          you: right(0),
          quill: wrong(),
        );
      }
      return m;
    }

    test('fills, arms once, and is spent hit or miss', () {
      final m = full();
      expect(m.armGavel(DuelSide.you), isTrue);
      expect(m.armGavel(DuelSide.you), isFalse);
      m.dropGavel(DuelSide.you);
      expect(m.vitals(DuelSide.you).gavel, 0);
      final chain = m.vitals(DuelSide.you).chain;
      final standing = m.vitals(DuelSide.quill).standing;
      final beat =
          m.resolveGavel(card(), side: DuelSide.you, answer: right(0.5));
      expect((beat as DuelHit).damage, 32);
      expect(beat.byGavel, isTrue);
      expect(m.vitals(DuelSide.quill).standing, standing - 32);
      expect(m.vitals(DuelSide.you).chain, chain);
    });

    test('a missed Gavel hurts nobody', () {
      final m = full()..armGavel(DuelSide.you);
      m.dropGavel(DuelSide.you);
      final standing = m.vitals(DuelSide.quill).standing;
      final beat = m.resolveGavel(card(), side: DuelSide.you, answer: null);
      expect((beat as DuelMiss).kind, DuelMissKind.gavelMissed);
      expect(m.vitals(DuelSide.quill).standing, standing);
    });

    test('an empty Gavel cannot be armed', () {
      expect(open().armGavel(DuelSide.you), isFalse);
    });

    test('the meter carries into the next round, Standing does not', () {
      final m = full();
      m
        ..endRound()
        ..beginRound();
      expect(m.gavelReady(DuelSide.you), isTrue);
      expect(m.vitals(DuelSide.quill).standing, 100);
      expect(m.vitals(DuelSide.you).chain, 0);
    });

    test('a Gavel question Quill answers alone is not in your review', () {
      final m = open()
        ..resolveGavel(card(), side: DuelSide.quill, answer: wrong());
      expect(m.log, isEmpty);
    });
  });

  test('two rounds win the duel', () {
    final m = open()..resolve(card(), you: right(0), quill: wrong());
    m.endRound();
    expect(m.isMatchPoint, isTrue);
    expect(m.isOver, isFalse);
    m
      ..beginRound()
      ..resolve(card(), you: wrong(), quill: right(0))
      ..endRound()
      ..beginRound()
      ..resolve(card(), you: right(0), quill: wrong())
      ..endRound();
    expect(m.winner, DuelSide.you);
    expect(
      m.rounds.map((r) => r.winner),
      [DuelSide.you, DuelSide.quill, DuelSide.you],
    );
  });

  test('the question clock grows with the text, from 10 to 20 seconds', () {
    expect(DuelRules.examSeconds(20), 10);
    expect(DuelRules.examSeconds(182), 14);
    expect(DuelRules.examSeconds(270), 19);
    expect(DuelRules.examSeconds(900), 20);
    expect(
      DuelRules.clockFor(10, DuelPace.steady),
      const Duration(seconds: 20),
    );
    expect(DuelRules.clockFor(10, DuelPace.untimed), isNull);
  });
}
