// lib/features/fcle/presentation/fcle_share_card.dart
//
// The score-challenge share artifact: "I got X of 80. Could you pass?"
// Off-screen 360x640 logical-pt canvas captured to PNG (1080x1920 at
// pixelRatio 3.0), sibling to EndlessShareCard.
// Positioning holds even here: a mock is practice, never the official
// exam, so the card says Mock FCLE and challenges, it does not certify.
//
// A share card is one fixed design, not a themed screen: it always uses
// the light colour roles and the bundled typefaces, whatever theme the
// app is in, and every text style is complete (nothing inherited from the
// host). It leaves the app, so it carries no names of people, schools or
// partner organisations.

import 'package:flutter/material.dart';

import '../../../app/theme/pf_tokens.dart';
import '../domain/fcle_question.dart';
import '../domain/mock_engine.dart';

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

class FcleShareCard extends StatelessWidget {
  const FcleShareCard({
    required this.result,
    required this.dateLabel,
    super.key,
  });

  final MockResult result;
  final String dateLabel;

  static const double canvasWidth = 360;
  static const double canvasHeight = 640;

  @override
  Widget build(BuildContext context) {
    final passed = result.passed;
    final passLine = (result.total * MockEngine.passFraction).ceil();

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
          Text(
            'Mock FCLE, Florida civic literacy',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _label(12),
          ),
          const SizedBox(height: 16),
          // The one accent block: the score and where it sits against the
          // passing bar.
          Container(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
            decoration: BoxDecoration(
              color: _c.accent,
              borderRadius: BorderRadius.circular(PfRadius.xl),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'My mock score',
                  style: _label(
                    13,
                    color: _c.onAccent,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${result.score}',
                          style: _heading(92, color: _c.onAccent, height: 1),
                        ),
                        TextSpan(
                          text: ' /${result.total}',
                          style: _heading(30, color: _c.onAccent, height: 1),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _VerdictPill(passed: passed),
                const SizedBox(height: 8),
                Text(
                  'Passing is $passLine of ${result.total}.',
                  style: _label(12, color: _c.onAccent),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: _c.panel,
              borderRadius: BorderRadius.circular(PfRadius.lg),
            ),
            child: Column(
              children: [
                for (final (i, d) in FcleDomain.values.indexed) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _DomainRow(label: d.label, score: result.perDomain[d]),
                ],
              ],
            ),
          ),
          const Spacer(),
          Text(
            'Could you pass the Florida civics exam?',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _heading(18),
          ),
          const SizedBox(height: 10),
          Text(
            'Beat my score at',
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

/// Above or below the bar, said three ways at once: a filled pill with a
/// check against a hollow outlined pill with an arrow, plus the words. It
/// never depends on colour.
class _VerdictPill extends StatelessWidget {
  const _VerdictPill({required this.passed});

  final bool passed;

  @override
  Widget build(BuildContext context) {
    final fg = passed ? _c.onStrong : _c.onAccent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: ShapeDecoration(
        color: passed ? _c.strong : null,
        // The same outline width either way, so both pills are one size.
        shape: StadiumBorder(
          side: BorderSide(
            color: passed ? _c.strong : _c.onAccent,
            width: 1.5,
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            passed ? Icons.check_circle_rounded : Icons.arrow_downward_rounded,
            size: 14,
            color: fg,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              passed ? 'Above the passing bar' : 'Below the bar, for now',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _label(12, color: fg, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _DomainRow extends StatelessWidget {
  const _DomainRow({required this.label, required this.score});

  final String label;
  final DomainScore? score;

  static const double _barHeight = 8;

  @override
  Widget build(BuildContext context) {
    final s = score;
    final fraction = s == null || s.total == 0 ? 0.0 : s.correct / s.total;
    final below = fraction < MockEngine.passFraction;
    final radius = BorderRadius.circular(_barHeight / 2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _label(11, weight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              s == null ? '·' : '${s.correct}/${s.total}',
              style: _label(12, color: _c.ink, weight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 5),
        // Solid at or above the passing fraction, a hollow outline below
        // it: the same rule as the in-app progress bar.
        LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final fillW = fraction == 0
                ? 0.0
                : (w * fraction.clamp(0.0, 1.0)).clamp(_barHeight, w);
            return Stack(
              children: [
                Container(
                  height: _barHeight,
                  decoration: BoxDecoration(
                    color: _c.control,
                    borderRadius: radius,
                  ),
                ),
                if (fillW > 0)
                  Container(
                    width: fillW,
                    height: _barHeight,
                    decoration: BoxDecoration(
                      color: below ? null : _c.progress,
                      border: below
                          ? Border.all(color: _c.risk, width: 2)
                          : null,
                      borderRadius: radius,
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
