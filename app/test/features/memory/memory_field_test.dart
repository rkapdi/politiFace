// The memory field shows how strong each card is without relying on
// colour (a shape per level, and words in the peek), and holds still when
// the system asks for reduced motion.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:politiface/features/memory/data/memory_service.dart';
import 'package:politiface/features/memory/presentation/memory_field.dart';

const _card = OrbitalCard(
  id: 'c1',
  politicianName: 'Ada Example',
  title: 'Senator',
  stability: 5,
  difficulty: 5,
  lastReviewedAtUnix: 0,
  level: 2,
);

/// Where the field draws [_card] while it is not turning.
Offset _markPosition(Rect field) {
  final angle = (_card.id.hashCode % 360) * math.pi / 180;
  final factor = 0.18 + math.log(_card.stability + 1) / math.log(366) * 0.74;
  final r = factor * field.shortestSide / 2;
  return field.center + Offset(math.cos(angle) * r, math.sin(angle) * r);
}

Widget _host({
  required bool reduceMotion,
  void Function(String)? onCardTap,
}) =>
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 320,
            child: MemoryField(orbits: const [_card], onCardTap: onCardTap),
          ),
        ),
      ),
    );

void main() {
  test('each level maps to a shape, weakest hollow and strongest a star', () {
    expect(memoryMarkForLevel(1), MemoryMark.hollow);
    expect(memoryMarkForLevel(2), MemoryMark.hollow);
    expect(memoryMarkForLevel(3), MemoryMark.dot);
    expect(memoryMarkForLevel(4), MemoryMark.dot);
    expect(memoryMarkForLevel(5), MemoryMark.star);
  });

  testWidgets('holds still under reduced motion, turns otherwise',
      (tester) async {
    await tester.pumpWidget(_host(reduceMotion: true));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(_host(reduceMotion: false));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('holding a mark peeks in words; a tap opens the card',
      (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(_host(reduceMotion: true, onCardTap: opened.add));
    await tester.pump();
    final at = _markPosition(tester.getRect(find.byType(MemoryField)));

    await tester.longPressAt(at);
    await tester.pump();
    expect(find.text('Ada Example'), findsOneWidget);
    expect(find.text('Level 2 of 5'), findsOneWidget);
    expect(opened, isEmpty);

    // The first tap only closes the peek.
    await tester.tapAt(at);
    await tester.pump();
    expect(find.text('Level 2 of 5'), findsNothing);
    expect(opened, isEmpty);

    await tester.tapAt(at);
    await tester.pump();
    expect(opened, ['c1']);
  });
}
