// lib/features/duel/presentation/duel_versus.dart
//
// You against Quill, until the student says they are ready.

import 'package:flutter/material.dart';

import '../domain/duel_rules.dart';
import 'duel_art.dart';

class DuelVersus extends StatelessWidget {
  const DuelVersus({
    required this.pace,
    required this.onReady,
    required this.onClose,
    super.key,
  });

  final DuelPace pace;
  final VoidCallback onReady;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final short = MediaQuery.sizeOf(context).height < 560;
    final fighter = short ? 84.0 : 148.0;
    return Stack(
      fit: StackFit.expand,
      children: [
        const CustomPaint(painter: _SplitPainter()),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    onPressed: onClose,
                    tooltip: 'Leave',
                    icon:
                        const Icon(Icons.close_rounded, color: DuelColors.ink),
                  ),
                ),
                Expanded(
                  child: _corner(
                    fighter: DuelFighter(side: DuelSide.you, size: fighter),
                    words: _words('You', 'Take the floor', start: true),
                    flip: false,
                  ),
                ),
                SizedBox(
                  height: short ? 56 : 96,
                  child: ExcludeSemantics(
                    child: Center(
                      child: FittedBox(
                        child: CustomPaint(
                          painter: const DuelBurst(color: DuelColors.ink),
                          child: SizedBox.square(
                            dimension: 96,
                            child: Center(
                              child: MediaQuery.withNoTextScaling(
                                child: Text(
                                  'VS',
                                  style:
                                      duelDisplay(36, color: DuelColors.gold),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _corner(
                    fighter: DuelFighter(side: DuelSide.quill, size: fighter),
                    words: _words(
                      'Quill',
                      'Practice bot, adjusts to you',
                      start: false,
                    ),
                    flip: true,
                  ),
                ),
                const SizedBox(height: 8),
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      const _Fact('Best of 3'),
                      const _Fact('Facts, faces, quickfire'),
                      _Fact(
                        switch (pace) {
                          DuelPace.standard => 'Speed counts',
                          DuelPace.steady => 'Double time',
                          DuelPace.untimed => 'No clock',
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                DuelButton(
                  label: 'I am ready',
                  fill: DuelColors.ink,
                  ink: DuelColors.cream,
                  border: DuelColors.cream,
                  onPressed: onReady,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _corner({
    required Widget fighter,
    required Widget words,
    required bool flip,
  }) {
    final art = FittedBox(fit: BoxFit.scaleDown, child: fighter);
    final text = Expanded(child: words);
    const gap = SizedBox(width: 14);
    return Row(children: flip ? [text, gap, art] : [art, gap, text]);
  }

  Widget _words(String name, String detail, {required bool start}) =>
      MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.4,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment:
              start ? CrossAxisAlignment.start : CrossAxisAlignment.end,
          children: [
            Text(name, style: duelDisplay(34, color: DuelColors.ink)),
            const SizedBox(height: 4),
            Text(
              detail,
              textAlign: start ? TextAlign.start : TextAlign.end,
              style: duelLabel(15, color: DuelColors.ink),
            ),
          ],
        ),
      );
}

class _Fact extends StatelessWidget {
  const _Fact(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: DuelColors.ink,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(text, style: duelLabel(13)),
      );
}

/// Orange above, violet below, split on a slant.
class _SplitPainter extends CustomPainter {
  const _SplitPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const DuelRays(
      base: DuelColors.you,
      ray: Color(0xFFFF9747),
      center: Alignment(-1, 0.1),
      count: 16,
    ).paint(canvas, size);
    final mid = size.height * 0.46;
    final lean = size.width * 0.13;
    canvas
      ..drawPath(
        Path()
          ..moveTo(0, mid + lean)
          ..lineTo(size.width, mid - lean)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close(),
        Paint()..color = DuelColors.quill,
      )
      ..drawLine(
        Offset(-10, mid + lean),
        Offset(size.width + 10, mid - lean),
        Paint()
          ..color = DuelColors.ink
          ..strokeWidth = 12,
      );
  }

  @override
  bool shouldRepaint(_SplitPainter oldDelegate) => false;
}
