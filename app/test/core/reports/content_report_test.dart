// What a report says about the item: the ids line up with the server's
// question bank, the version changes when the text does, and the wire
// values match the database's allowed values.

import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/core/reports/content_report.dart';
import 'package:politiface/features/fcle/domain/fcle_question.dart';
import 'package:politiface/features/fcle/domain/mock_engine.dart';
import 'package:politiface/features/fcle/domain/server_ids.dart';

FcleQuestion _q({String id = 'usconst-q1', String explanation = 'Because.'}) =>
    FcleQuestion(
      id: id,
      domain: FcleDomain.usConstitution,
      stem: 'Which article creates Congress?',
      options: const [
        FcleOption(key: 'a', text: 'Article I'),
        FcleOption(key: 'b', text: 'Article II'),
      ],
      answerKey: 'a',
      explanation: explanation,
      citation: 'https://constitution.congress.gov/',
      difficulty: 1,
    );

void main() {
  test('a bundled question reports its server id', () {
    final t = ContentReportTarget.question(_q(), surface: 'practice');
    expect(t.type, ReportContentType.question);
    expect(t.id, serverUuidForQuestion('usconst-q1'));
    expect(t.surface, 'practice');
  });

  test('a server-assembled question keeps its server id', () {
    final q = _q(id: 'server:00000000-0000-0000-0000-0000000000aa');
    expect(serverIdOfQuestion(q), '00000000-0000-0000-0000-0000000000aa');
  });

  test('the version is short, stable, and changes with the text', () {
    final a = questionVersion(_q());
    expect(a, hasLength(12));
    expect(questionVersion(_q()), a);
    expect(questionVersion(_q(explanation: 'Because Article I.')), isNot(a));
  });

  test('wire values match the database checks', () {
    expect(ReportContentType.values.map((t) => t.wire), [
      'question',
      'explanation',
      'pulse_story',
      'executive_order',
      'bill',
      'member',
      'vocabulary',
      'daily_five',
      'duel_card',
      'other',
    ]);
    expect(ReportReason.values.map((r) => r.wire), [
      'wrong_fact',
      'outdated',
      'wrong_answer',
      'source_mismatch',
      'unclear',
      'one_sided',
      'other',
    ]);
  });

  test('a mock review keeps the score and knows when it cannot grade', () {
    const base = MockResult(score: 1, total: 2, passed: false, perDomain: {});
    final r = base.withReview([
      MockReviewItem(question: _q(), chosenKey: 'b'),
      MockReviewItem(question: _q(id: 'server:x').copyWithNoKey(), chosenKey: 'a'),
    ]);
    expect(r.score, 1);
    expect(r.review.first.correct, isFalse);
    expect(r.review.last.correct, isNull);
  });
}

extension on FcleQuestion {
  FcleQuestion copyWithNoKey() => FcleQuestion(
        id: id,
        domain: domain,
        stem: stem,
        options: options,
        answerKey: '',
        explanation: '',
        citation: citation,
        difficulty: difficulty,
      );
}
