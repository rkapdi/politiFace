// lib/features/endless/presentation/endless_share_card.dart
//
// The Endless share artifact: the run's best streak, with correct/total
// and accuracy under it. Off-screen 360x640 logical-pt canvas captured to
// PNG (1080x1920 at pixelRatio 3.0), sibling to FcleShareCard.
//
// A share card is one fixed design, not a themed screen: it always uses
// the light colour roles and the bundled typefaces, whatever theme the
// app is in, and every text style is complete (nothing inherited from the
// host). It leaves the app, so it carries no names of people, schools or
// partner organisations.

import 'package:flutter/material.dart';

import '../../../app/theme/pf_tokens.dart';

const _c = PfColors.light;

/// Headings and numbers: the heavy heading face.
TextStyle _heading(double size, {Color? color, double height = 1.2}) =>
    TextStyle(
      inherit: false,
      fontFamily: kPfDisplayFamily,
      fontSize: size,
      fontWeight: FontWeight.w800,
      height: height,
      letterSpacing: -0.01 * size,
      color: color ?? _c.ink,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// Labels and captions: the body face.
TextStyle _label(
  double size, {
  Color? color,
  FontWeight weight = FontWeight.w600,
}) =>
    TextStyle(
      inherit: false,
      fontFamily: kPfFontFamily,
      fontSize: size,
      fontWeight: weight,
      height: 1.2,
      color: color ?? _c.ink2,
    );

class EndlessShareCard extends StatelessWidget {
  const EndlessShareCard({
    required this.currentStreak,
    required this.bestStreak,
    required this.totalCorrect,
    required this.totalAnswered,
    required this.dateLabel,
    super.key,
  });

  final int currentStreak;
  final int bestStreak;
  final int totalCorrect;
  final int totalAnswered;
  final String dateLabel;

  static const double canvasWidth = 360;
  static const double canvasHeight = 640;

  @override
  Widget build(BuildContext context) {
    final accuracy = totalAnswered == 0
        ? 0
        : ((totalCorrect / totalAnswered) * 100).round();

    return Container(
      width: canvasWidth,
      height: canvasHeight,
      color: _c.canvas,
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Politiface', style: _heading(22, height: 1)),
              ),
              Text(dateLabel, style: _label(12)),
            ],
          ),
          const SizedBox(height: 4),
          Text('Endless run', style: _label(12)),
          const SizedBox(height: 16),
          // The one accent block: the streak.
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: _c.accent,
                borderRadius: BorderRadius.circular(PfRadius.xl),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Streak',
                    style: _label(
                      15,
                      color: _c.onAccent,
                      weight: FontWeight.w700,
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$bestStreak',
                      style: _heading(150, color: _c.onAccent, height: 1.05),
                    ),
                  ),
                  Text(
                    'in a row',
                    style: _label(
                      15,
                      color: _c.onAccent,
                      weight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: _c.panel,
              borderRadius: BorderRadius.circular(PfRadius.lg),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _StatBlock(
                    label: 'Correct',
                    value: '$totalCorrect/$totalAnswered',
                  ),
                ),
                Container(width: 1, height: 36, color: _c.line),
                Expanded(
                  child: _StatBlock(label: 'Accuracy', value: '$accuracy%'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Beat it at',
            textAlign: TextAlign.center,
            style: _label(11),
          ),
          const SizedBox(height: 2),
          Text(
            'politiface.app',
            textAlign: TextAlign.center,
            style: _heading(20),
          ),
        ],
      ),
    );
  }
}

class _StatBlock extends StatelessWidget {
  const _StatBlock({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(label, style: _label(11, weight: FontWeight.w700)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: _heading(22)),
          ),
        ],
      );
}
