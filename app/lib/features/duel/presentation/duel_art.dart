// lib/features/duel/presentation/duel_art.dart
//
// Duel's look: its colours, its type, the two fighters, and the stage they
// stand on. Everything is drawn, so it is sharp at any size and nothing has
// to load. A fight keeps these colours in both app themes, like a game
// board; the lobby and the review use the app's own theme.
//
// Officials never appear here. Their portraits belong on question cards
// only, never on a fighter, a hit or a banner.

import 'dart:math';

import 'package:flutter/material.dart';

import '../../../app/theme/pf_tokens.dart';
import '../domain/duel_rules.dart';

abstract final class DuelColors {
  static const ink = Color(0xFF2A1A12);
  static const cream = Color(0xFFFFF4E8);
  static const ground = Color(0xFF1B1310);
  static const panel = Color(0xFF2A1E19);
  static const line = Color(0xFF4A382F);
  static const muted = Color(0xFFC9B2A3);
  static const gold = Color(0xFFFFC857);

  static const you = Color(0xFFFF7A1A);
  static const youDark = Color(0xFFD95F06);
  static const quill = Color(0xFFB79BFF);
  static const quillDark = Color(0xFF7C5FD0);

  static const right = Color(0xFF7BD3A0);
  static const rightFill = Color(0xFF1F3A2B);

  static Color of(DuelSide s) => s == DuelSide.you ? you : quill;
}

/// Headings in a fight.
TextStyle duelDisplay(double size, {Color color = DuelColors.cream}) =>
    TextStyle(
      fontFamily: kPfDisplayFamily,
      fontWeight: FontWeight.w800,
      fontSize: size,
      height: 1.05,
      letterSpacing: -0.01 * size,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

/// Labels in a fight.
TextStyle duelLabel(
  double size, {
  Color color = DuelColors.cream,
  FontWeight weight = FontWeight.w700,
}) =>
    TextStyle(
      fontFamily: kPfFontFamily,
      fontWeight: weight,
      fontSize: size,
      height: 1.25,
      color: color,
    );

/// How a fighter is standing.
enum DuelPose { guard, cheer, down }

class DuelFighter extends StatelessWidget {
  const DuelFighter({
    required this.side,
    this.pose = DuelPose.guard,
    this.faceLeft,
    this.size = 96,
    super.key,
  });

  final DuelSide side;
  final DuelPose pose;

  /// Quill faces left by default, toward the student.
  final bool? faceLeft;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          size: Size(
            size,
            size * _FighterPainter.box.height / _FighterPainter.box.width,
          ),
          painter: _FighterPainter(
            side: side,
            pose: pose,
            faceLeft: faceLeft ?? side == DuelSide.quill,
          ),
        ),
      );
}

class _FighterPainter extends CustomPainter {
  const _FighterPainter({
    required this.side,
    required this.pose,
    required this.faceLeft,
  });

  final DuelSide side;
  final DuelPose pose;
  final bool faceLeft;

  /// The drawing's own coordinate space.
  static const box = Rect.fromLTWH(-12, -12, 124, 136);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / box.width);
    canvas.translate(-box.left, -box.top);
    if (faceLeft) {
      canvas.translate(100, 0);
      canvas.scale(-1, 1);
    }

    final isQuill = side == DuelSide.quill;
    final main = DuelColors.of(side);
    final dark = isQuill ? DuelColors.quillDark : DuelColors.youDark;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = DuelColors.ink;
    void shape(Path p, Color fill) {
      canvas.drawPath(p, Paint()..color = fill);
      canvas.drawPath(p, outline);
    }

    canvas.drawOval(
      Rect.fromCenter(center: const Offset(50, 114), width: 62, height: 10),
      Paint()..color = const Color(0x4D000000),
    );
    if (pose == DuelPose.down) {
      // Flat on the floor.
      canvas.translate(-8, 122);
      canvas.rotate(-pi / 2);
      canvas.translate(0, -8);
    }

    Path feet(double x) => Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 98, 19, 13),
          const Radius.circular(6),
        ),
      );
    Path ball(double x, double y, double r) =>
        Path()..addOval(Rect.fromCircle(center: Offset(x, y), radius: r));

    shape(feet(27), dark);
    shape(feet(54), dark);
    shape(pose == DuelPose.cheer ? ball(14, 34, 9) : ball(21, 80, 9), dark);

    if (isQuill) {
      shape(
        Path()
          ..moveTo(46, 30)
          ..cubicTo(38, 10, 54, -6, 72, -4)
          ..cubicTo(61, 6, 63, 20, 57, 30)
          ..close(),
        DuelColors.cream,
      );
      canvas.drawLine(
        const Offset(50, 28),
        const Offset(63, 3),
        Paint()
          ..color = DuelColors.ink
          ..strokeWidth = 2,
      );
    }

    final body = isQuill
        ? (Path()
          ..moveTo(50, 26)
          ..cubicTo(74, 26, 82, 46, 80, 72)
          ..cubicTo(79, 92, 70, 102, 50, 102)
          ..cubicTo(30, 102, 21, 92, 20, 72)
          ..cubicTo(18, 46, 26, 26, 50, 26)
          ..close())
        : (Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(20, 26, 60, 76),
              const Radius.circular(30),
            ),
          ));
    shape(body, main);
    canvas.drawPath(
      Path()
        ..moveTo(31, 40)
        ..quadraticBezierTo(39, 31, 50, 31),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x8CFFFFFF),
    );

    if (!isQuill) {
      shape(
        Path()..addRect(const Rect.fromLTWH(21, 45, 58, 9)),
        DuelColors.cream,
      );
      shape(
        Path()
          ..moveTo(22, 47)
          ..relativeLineTo(-15, -7)
          ..relativeLineTo(4, 9)
          ..relativeLineTo(-9, 4)
          ..relativeLineTo(20, 2)
          ..close(),
        DuelColors.cream,
      );
    }

    _face(canvas);

    final fist = pose == DuelPose.cheer ? ball(86, 30, 11) : ball(86, 82, 11);
    shape(fist, DuelColors.cream);
    canvas.restore();
  }

  void _face(Canvas canvas) {
    final ink = Paint()..color = DuelColors.ink;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..color = DuelColors.ink;
    switch (pose) {
      case DuelPose.down:
        for (final x in [59.0, 74.0]) {
          canvas
            ..drawLine(Offset(x - 4, 63), Offset(x + 4, 71), line)
            ..drawLine(Offset(x + 4, 63), Offset(x - 4, 71), line);
        }
      case DuelPose.cheer:
        for (final x in [58.0, 74.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(x - 5, 69)
              ..quadraticBezierTo(x, 61, x + 5, 69),
            line,
          );
        }
        canvas.drawPath(
          Path()
            ..moveTo(58, 78)
            ..quadraticBezierTo(66, 88, 74, 78)
            ..close(),
          ink,
        );
      case DuelPose.guard:
        canvas
          ..drawOval(
            Rect.fromCenter(
              center: const Offset(59, 68),
              width: 9,
              height: 13,
            ),
            ink,
          )
          ..drawOval(
            Rect.fromCenter(center: const Offset(73, 68), width: 8, height: 13),
            ink,
          )
          ..drawCircle(
            const Offset(60.5, 65.5),
            1.6,
            Paint()..color = Colors.white,
          )
          ..drawCircle(
            const Offset(74.2, 65.5),
            1.4,
            Paint()..color = Colors.white,
          )
          ..drawLine(const Offset(52, 58), const Offset(63, 61), line)
          ..drawLine(const Offset(79, 58), const Offset(72, 61), line);
    }
  }

  @override
  bool shouldRepaint(_FighterPainter oldDelegate) =>
      oldDelegate.side != side ||
      oldDelegate.pose != pose ||
      oldDelegate.faceLeft != faceLeft;
}

/// Light rays fanning out from [center] (0 to 1 in both directions).
class DuelRays extends CustomPainter {
  const DuelRays({
    required this.base,
    required this.ray,
    this.center = Alignment.bottomCenter,
    this.count = 14,
  });

  final Color base;
  final Color ray;
  final Alignment center;
  final int count;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(rect)
      ..drawRect(rect, Paint()..color = base);
    final from = center.withinRect(rect);
    final reach = size.longestSide * 2;
    final step = 2 * pi / (count * 2);
    final paint = Paint()..color = ray;
    for (var i = 0; i < count; i++) {
      final a = i * 2 * step;
      canvas.drawPath(
        Path()
          ..moveTo(from.dx, from.dy)
          ..lineTo(from.dx + reach * cos(a), from.dy + reach * sin(a))
          ..lineTo(
            from.dx + reach * cos(a + step),
            from.dy + reach * sin(a + step),
          )
          ..close(),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(DuelRays oldDelegate) =>
      oldDelegate.base != base ||
      oldDelegate.ray != ray ||
      oldDelegate.center != center ||
      oldDelegate.count != count;
}

/// The fight's backdrop: rays, a half sun, two columns and the floor.
class DuelStagePainter extends CustomPainter {
  const DuelStagePainter();

  /// Where the floor starts, as a share of the height.
  static const floorAt = 0.86;

  @override
  void paint(Canvas canvas, Size size) {
    const DuelRays(
      base: Color(0xFF2B1A12),
      ray: Color(0xFF3B2416),
      center: Alignment(0, 0.7),
    ).paint(canvas, size);
    final rect = Offset.zero & size;
    final floor = size.height * floorAt;
    canvas
      ..save()
      ..clipRect(rect)
      ..save()
      ..clipRect(Rect.fromLTRB(0, 0, size.width, floor));
    final sun = Offset(size.width / 2, floor);
    final r = min(size.width * 0.26, size.height * 0.72);
    canvas
      ..drawCircle(sun, r, Paint()..color = const Color(0xFFE56A12))
      ..drawCircle(sun, r * 0.56, Paint()..color = const Color(0xFFF5A94A));
    final stone = Paint()..color = const Color(0xFF20140E);
    for (final left in [true, false]) {
      double x(double v) => left ? v : size.width - v;
      Rect bar(double a, double b, double top, double bottom) =>
          Rect.fromLTRB(min(x(a), x(b)), top, max(x(a), x(b)), bottom);
      final top = size.height * 0.2;
      canvas
        ..drawRect(bar(0, 64, top, top + 9), stone)
        ..drawRect(bar(0, 58, top + 12, top + 18), stone)
        ..drawRect(bar(8, 22, top + 18, floor), stone)
        ..drawRect(bar(34, 48, top + 18, floor), stone);
    }
    canvas
      ..restore()
      ..drawRect(
        Rect.fromLTRB(0, floor, size.width, size.height),
        Paint()..color = const Color(0xFF33251F),
      )
      ..drawRect(
        Rect.fromLTRB(0, floor, size.width, floor + 2),
        Paint()..color = const Color(0xFF4A382F),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(DuelStagePainter oldDelegate) => false;
}

/// The "VS" burst.
class DuelBurst extends CustomPainter {
  const DuelBurst({required this.color, this.points = 12});

  final Color color;
  final int points;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? outer : outer * 0.78;
      final a = pi * i / points - pi / 2;
      final p = c + Offset(r * cos(a), r * sin(a));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(DuelBurst oldDelegate) =>
      oldDelegate.color != color || oldDelegate.points != points;
}

/// A slanted bar that empties toward the outside of the screen.
class DuelStandingBar extends StatelessWidget {
  const DuelStandingBar({
    required this.side,
    required this.standing,
    super.key,
  });

  final DuelSide side;
  final int standing;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final to = standing / DuelRules.fullStanding;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: to),
      duration: Duration(milliseconds: still ? 0 : 420),
      curve: Curves.easeOutCubic,
      builder: (_, value, __) => CustomPaint(
        size: const Size(double.infinity, 20),
        painter: _BarPainter(side: side, value: value),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter({required this.side, required this.value});

  final DuelSide side;
  final double value;

  @override
  void paint(Canvas canvas, Size size) {
    if (side == DuelSide.quill) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    const slant = 8.0;
    final outline = Path()
      ..moveTo(slant, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width - slant, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas
      ..drawPath(outline, Paint()..color = const Color(0xFF0F0A08))
      ..save()
      ..clipPath(outline)
      // Full toward the clock, so both bars drain outward.
      ..drawRect(
        Rect.fromLTRB(size.width * (1 - value), 0, size.width, size.height),
        Paint()..color = DuelColors.of(side),
      );
    final tick = Paint()
      ..color = DuelColors.ink.withOpacity(0.55)
      ..strokeWidth = 1.5;
    for (var i = 1; i < 5; i++) {
      final x = size.width * i / 5;
      canvas.drawLine(Offset(x + 2, 0), Offset(x - 2, size.height), tick);
    }
    canvas
      ..restore()
      ..drawPath(
        outline,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..color = DuelColors.cream,
      );
  }

  @override
  bool shouldRepaint(_BarPainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.side != side;
}

/// A fight button: slightly slanted, at least 56 points tall.
class DuelButton extends StatelessWidget {
  const DuelButton({
    required this.label,
    required this.onPressed,
    this.fill = DuelColors.you,
    this.ink = DuelColors.ink,
    this.border,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color fill;
  final Color ink;
  final Color? border;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: fill,
            foregroundColor: ink,
            minimumSize: const Size(0, 58),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(PfRadius.lg),
              side: border == null
                  ? BorderSide.none
                  : BorderSide(color: border!, width: 2),
            ),
          ),
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.6,
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: duelDisplay(20, color: ink),
            ),
          ),
        ),
      );
}
