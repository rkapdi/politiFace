// lib/features/duel/presentation/duel_share_card.dart
//
// The picture a student shares after a duel: 360 by 640 points, captured
// off screen. It leaves the app, so it names nobody and always says Quill
// is a bot.

import 'package:flutter/material.dart';

import '../domain/duel_match.dart';
import '../domain/duel_rules.dart';
import 'duel_art.dart';

class DuelShareCard extends StatelessWidget {
  const DuelShareCard({required this.match, super.key});

  final DuelMatch match;

  static const double canvasWidth = 360;
  static const double canvasHeight = 640;

  @override
  Widget build(BuildContext context) {
    final won = match.winner == DuelSide.you;
    final stats = match.stats(DuelSide.you);
    final mine = match.wins(DuelSide.you);
    final theirs = match.wins(DuelSide.quill);
    return DefaultTextStyle(
      style: duelLabel(14, color: DuelColors.ink),
      child: CustomPaint(
        size: const Size(canvasWidth, canvasHeight),
        painter: won
            ? const DuelRays(
                base: DuelColors.you,
                ray: Color(0xFFFF9747),
                center: Alignment(0, -0.1),
              )
            : const DuelRays(
                base: DuelColors.quill,
                ray: Color(0xFFC8B2FF),
                center: Alignment(0, -0.1),
              ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(26, 28, 26, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Politiface Duel',
                style: duelDisplay(20, color: DuelColors.ink),
              ),
              const SizedBox(height: 18),
              Text(
                won ? 'The floor is mine.' : 'Quill got me this time.',
                style: duelDisplay(40, color: DuelColors.ink),
              ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  DuelFighter(
                    side: DuelSide.you,
                    size: 128,
                    pose: won ? DuelPose.cheer : DuelPose.guard,
                  ),
                  DuelFighter(
                    side: DuelSide.quill,
                    size: 128,
                    pose: won ? DuelPose.guard : DuelPose.cheer,
                  ),
                ],
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: DuelColors.ink,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Column(
                  children: [
                    Text(
                      '$mine to $theirs',
                      style: duelDisplay(44, color: DuelColors.gold),
                    ),
                    Text(
                      'against Quill, the practice bot',
                      style: duelLabel(13, color: DuelColors.muted),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${stats.correct} of ${stats.answered} right   '
                      'Best chain ${stats.bestChain}',
                      style: duelLabel(15),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Your turn. politiface.app',
                textAlign: TextAlign.center,
                style: duelLabel(15, color: DuelColors.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
