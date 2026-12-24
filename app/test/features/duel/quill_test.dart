import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/duel/domain/duel_question.dart';
import 'package:politiface/features/duel/domain/quill.dart';

import 'duel_fixtures.dart';

List<QuillPlan> _plans(DuelFormat format) {
  final quill = Quill(Random(3));
  return [
    for (var i = 0; i < 4000; i++)
      quill.plan(
        card(format: format),
        profile: const QuillProfile(),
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
}
