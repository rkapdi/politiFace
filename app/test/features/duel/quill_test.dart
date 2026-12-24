import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/duel/domain/duel_question.dart';
import 'package:politiface/features/duel/domain/quill.dart';

import 'duel_fixtures.dart';

List<QuillPlan> _plans(
  DuelFormat format, {
  QuillProfile profile = const QuillProfile(),
}) {
  final quill = Quill(Random(3));
  return [
    for (var i = 0; i < 4000; i++)
      quill.plan(
        card(format: format),
        profile: profile,
        yourStanding: 50,
        quillStanding: 50,
        yourWins: 0,
        quillWins: 0,
      ),
  ];
}

double _right(List<QuillPlan> plans) =>
    plans.where((p) => p.index == 0).length / plans.length;

void main() {
  test('Quill plays a little below the student on exam cards', () {
    // 0.7 for the student, 0.03 less for Quill.
    expect(_right(_plans(DuelFormat.exam)), closeTo(0.67, 0.03));
  });

  test('Quill does a little better on the quick cards', () {
    expect(_right(_plans(DuelFormat.trueFalse)), closeTo(0.73, 0.03));
  });

  test("Quill's speed varies around the student's own", () {
    final used = [for (final p in _plans(DuelFormat.exam)) p.used];
    final mean = used.reduce((a, b) => a + b) / used.length;
    expect(mean, closeTo(0.45 * 0.97, 0.02));
    expect(used.reduce(max), greaterThan(mean * 1.2));
    expect(used.reduce(min), lessThan(mean * 0.8));
  });

  test('Quill gets tougher when the student wins, easier when they lose', () {
    const even = QuillProfile();
    // 0.05 times how far the result is from winning 55 percent of the time.
    expect(even.afterMatch(studentWon: true).edge, closeTo(0.0225, 1e-9));
    expect(even.afterMatch(studentWon: false).edge, closeTo(-0.0275, 1e-9));
  });

  test('a tougher Quill is both faster and right more often', () {
    double mean(List<QuillPlan> plans) =>
        plans.map((p) => p.used).reduce((a, b) => a + b) / plans.length;
    final even = _plans(DuelFormat.exam);
    final tough =
        _plans(DuelFormat.exam, profile: const QuillProfile(edge: 0.2));
    expect(mean(tough), lessThan(mean(even)));
    expect(_right(tough), greaterThan(_right(even)));
  });
}
