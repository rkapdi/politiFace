// lib/features/memory/presentation/memory_field.dart
//
// The memory field: every reviewed card as one mark on a slowly turning
// set of rings.
//
// How strong a memory is can be read three ways, none of them colour
// alone:
//   - position: the further a mark sits from the center, the longer the
//     memory lasts, and the rings are labelled with their star level;
//   - shape: a hollow ring (levels 1 and 2), a filled dot (levels 3 and
//     4) or a star (level 5);
//   - the peek popover, which says the level, recall and days in words.
//
// Around each mark a thin arc shows the chance of recall right now: a full
// circle is certain, a sliver is nearly forgotten.
//
// Motion (the turn, the breathing, the sweep) stops when the system asks
// for reduced motion; everything stays readable as a still picture.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../shared/widgets/pf/pf_kit.dart';
import '../data/memory_service.dart';

/// The shapes that carry a memory state, so it never rests on colour.
enum MemoryMark {
  /// Weak or forgotten: an outlined ring.
  hollow,

  /// Recalled with effort: a filled diamond.
  diamond,

  /// Holding: a filled dot.
  dot,

  /// Mastered, or recalled easily: a filled star.
  star,
}

/// The mark for a mastery level (1 to 5).
MemoryMark memoryMarkForLevel(int level) {
  if (level >= 5) return MemoryMark.star;
  if (level >= 3) return MemoryMark.dot;
  return MemoryMark.hollow;
}

Path _starPath(Offset center, double outer) {
  final inner = outer * 0.5;
  final path = Path();
  for (var i = 0; i < 10; i++) {
    final radius = i.isEven ? outer : inner;
    final angle = -math.pi / 2 + i * math.pi / 5;
    final x = center.dx + math.cos(angle) * radius;
    final y = center.dy + math.sin(angle) * radius;
    if (i == 0) {
      path.moveTo(x, y);
    } else {
      path.lineTo(x, y);
    }
  }
  return path..close();
}

/// Paints one [mark] of nominal radius [r] at [center].
void paintMemoryMark(
  Canvas canvas,
  Offset center,
  double r,
  MemoryMark mark,
  PfColors c,
) {
  switch (mark) {
    case MemoryMark.hollow:
      // Filled with the surface so lines behind it do not show through.
      canvas.drawCircle(center, r, Paint()..color = c.panel);
      canvas.drawCircle(
        center,
        r - 0.9,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = c.risk,
      );
    case MemoryMark.diamond:
      final d = r * 1.25;
      canvas.drawPath(
        Path()
          ..moveTo(center.dx, center.dy - d)
          ..lineTo(center.dx + d, center.dy)
          ..lineTo(center.dx, center.dy + d)
          ..lineTo(center.dx - d, center.dy)
          ..close(),
        Paint()..color = c.borderline,
      );
    case MemoryMark.dot:
      canvas.drawCircle(center, r, Paint()..color = c.pass);
    case MemoryMark.star:
      canvas.drawPath(_starPath(center, r * 1.5), Paint()..color = c.pass);
  }
}

/// A [MemoryMark] as a small picture, for legends. Decorative: the word
/// next to it carries the meaning.
class MemoryMarkIcon extends StatelessWidget {
  const MemoryMarkIcon(this.mark, {this.size = 14, super.key});

  final MemoryMark mark;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(
          size: Size.square(size),
          painter: _MarkPainter(mark, context.pf),
        ),
      );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.mark, this.colors);

  final MemoryMark mark;
  final PfColors colors;

  @override
  void paint(Canvas canvas, Size size) => paintMemoryMark(
        canvas,
        size.center(Offset.zero),
        size.shortestSide * 0.32,
        mark,
        colors,
      );

  @override
  bool shouldRepaint(covariant _MarkPainter old) =>
      old.mark != mark || old.colors != colors;
}

class MemoryField extends StatefulWidget {
  const MemoryField({required this.orbits, this.onCardTap, super.key});
  final List<OrbitalCard> orbits;

  /// Called when a card's mark is tapped. Tapping opens that card's
  /// retention detail; long-press still shows the quick-peek popover. Kept
  /// as a callback so this widget stays free of routing dependencies.
  final void Function(String cardId)? onCardTap;

  @override
  State<MemoryField> createState() => _MemoryFieldState();
}

double _stabilityRadiusFactor(double s) {
  final clamped = s.clamp(0.5, 365.0);
  final log = math.log(clamped + 1) / math.log(366);
  return 0.18 + log * 0.74;
}

double _orbRetrievability(OrbitalCard o, int nowSeconds) {
  if (o.lastReviewedAtUnix == 0) return 1;
  final elapsedDays = (nowSeconds - o.lastReviewedAtUnix) / 86400.0;
  final s = math.max(0.1, o.stability);
  return 1.0 / (1.0 + elapsedDays / (9.0 * s));
}

class _OrbHit {
  const _OrbHit(this.card, this.pos);
  final OrbitalCard card;
  final Offset pos;
}

class _MemoryFieldState extends State<MemoryField>
    with TickerProviderStateMixin {
  late final AnimationController _rotation;
  late final AnimationController _breath;
  late final AnimationController _sweep;

  OrbitalCard? _selected;
  Offset? _selectedPos;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _rotation = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    );
    _breath = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );
    _sweep = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _pause();
    } else if (_selected == null) {
      _run();
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    _breath.dispose();
    _sweep.dispose();
    super.dispose();
  }

  void _run() {
    if (_reduceMotion) return;
    if (!_rotation.isAnimating) _rotation.repeat();
    if (!_breath.isAnimating) _breath.repeat();
    if (!_sweep.isAnimating) _sweep.repeat();
  }

  void _pause() {
    _rotation.stop(canceled: false);
    _breath.stop(canceled: false);
    _sweep.stop(canceled: false);
  }

  _OrbHit? _hitTest(Offset tap, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final orbitAngle = _rotation.value * 2 * math.pi;
    OrbitalCard? best;
    Offset? bestPos;
    var bestDist = 32.0; // generous touch tolerance for moving marks
    for (final o in widget.orbits) {
      final hash = o.id.hashCode;
      final baseAngle = (hash % 360) * math.pi / 180;
      final worldAngle = baseAngle + orbitAngle;
      final r = _stabilityRadiusFactor(o.stability) * radius;
      final pos = Offset(
        center.dx + math.cos(worldAngle) * r,
        center.dy + math.sin(worldAngle) * r,
      );
      final dist = (pos - tap).distance;
      if (dist < bestDist) {
        bestDist = dist;
        best = o;
        bestPos = pos;
      }
    }
    if (best == null || bestPos == null) return null;
    return _OrbHit(best, bestPos);
  }

  void _handleLongPress(LongPressStartDetails details, Size size) {
    final hit = _hitTest(details.localPosition, size);
    if (hit == null) return;
    setState(() {
      _selected = hit.card;
      _selectedPos = hit.pos;
    });
    _pause();
  }

  void _handleTap(TapUpDetails details, Size size) {
    // A peek popover is showing: the first tap just dismisses it.
    if (_selected != null) {
      _dismiss();
      return;
    }
    final hit = _hitTest(details.localPosition, size);
    if (hit == null) return;
    widget.onCardTap?.call(hit.card.id);
  }

  void _dismiss() {
    if (_selected == null) return;
    setState(() {
      _selected = null;
      _selectedPos = null;
    });
    _run();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    final textScaler = MediaQuery.textScalerOf(context);
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          return Stack(
            // The peek popover may grow past the square with large text.
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_rotation, _breath, _sweep]),
                  builder: (context, _) => CustomPaint(
                    painter: _MemoryFieldPainter(
                      orbits: widget.orbits,
                      rotation: _rotation.value,
                      breath: _breath.value,
                      sweep: _sweep.value,
                      showSweep: !_reduceMotion,
                      colors: c,
                      labelStyle: theme.textTheme.labelSmall!,
                      hintStyle: theme.textTheme.bodySmall!,
                      textScaler: textScaler,
                      selectedId: _selected?.id,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                // The field is a painted canvas; per-mark semantics would
                // need a custom semantics tree (VPAT work item). The
                // accessible path is the strongest-cards list below, which
                // opens the same detail screens.
                child: Semantics(
                  label: 'Memory field visualization. Cards sit further from '
                      'the center the stronger your memory of them is. Use '
                      'the list below to open any card.',
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onLongPressStart: (d) => _handleLongPress(d, size),
                    onTapUp: (d) => _handleTap(d, size),
                  ),
                ),
              ),
              if (_selected != null && _selectedPos != null)
                _OrbPopover(
                  card: _selected!,
                  orbPos: _selectedPos!,
                  fieldSize: size,
                  onDismiss: _dismiss,
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The quick peek shown while a mark is held: who the card is, its level,
/// and three plain numbers. It reads as ink on a solid fill in both themes.
class _OrbPopover extends StatelessWidget {
  const _OrbPopover({
    required this.card,
    required this.orbPos,
    required this.fieldSize,
    required this.onDismiss,
  });

  final OrbitalCard card;
  final Offset orbPos;
  final Size fieldSize;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    const margin = 8.0;
    const orbGap = 14.0;

    // Sized by its content, so large text is never clipped. The estimate
    // only decides which side of the mark it opens on.
    final textScale =
        MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final width = math.max<double>(
      0,
      math.min(fieldSize.width - margin * 2, 248.0 * textScale),
    );
    final estimatedHeight = 124.0 * textScale;
    final useAbove = orbPos.dy - estimatedHeight - orbGap >= margin;
    final x = (orbPos.dx - width / 2)
        .clamp(margin, math.max(margin, fieldSize.width - width - margin))
        .toDouble();

    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final retrievability = _orbRetrievability(card, nowSeconds);
    final elapsedDays = card.lastReviewedAtUnix == 0
        ? 0.0
        : (nowSeconds - card.lastReviewedAtUnix) / 86400.0;
    final theme = Theme.of(context);
    final c = context.pf;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Positioned(
      left: x,
      width: width,
      top: useAbove
          ? null
          : math.max(
              margin,
              math.min(
                orbPos.dy + orbGap,
                fieldSize.height - estimatedHeight - margin,
              ),
            ),
      bottom: useAbove ? fieldSize.height - orbPos.dy + orbGap : null,
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: reduceMotion ? 1 : 0.85, end: 1),
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 160),
          curve: Curves.easeOutBack,
          builder: (context, scale, child) => Transform.scale(
            scale: scale,
            alignment: useAbove ? Alignment.bottomCenter : Alignment.topCenter,
            child: Opacity(opacity: math.min(1, scale), child: child),
          ),
          child: Material(
            color: c.strong,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(PfRadius.md),
            ),
            child: Padding(
              padding: const EdgeInsets.all(PfSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    card.politicianName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: c.onStrong,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    card.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: c.onStrong,
                    ),
                  ),
                  const SizedBox(height: PfSpace.sm),
                  PfPill(
                    icon: Icons.star_rounded,
                    label: 'Level ${card.level} of 5',
                  ),
                  const SizedBox(height: PfSpace.sm),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _StatChip(
                          label: 'Recall',
                          value: '${(retrievability * 100).round()}%',
                        ),
                      ),
                      const SizedBox(width: PfSpace.sm),
                      Expanded(
                        child: _StatChip(
                          label: 'Lasts',
                          value: _formatDays(card.stability),
                        ),
                      ),
                      const SizedBox(width: PfSpace.sm),
                      Expanded(
                        child: _StatChip(
                          label: 'Seen',
                          value: _formatElapsed(
                            elapsedDays,
                            card.lastReviewedAtUnix,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatDays(double d) {
    if (d < 1) {
      final hours = (d * 24).round();
      return '${hours}h';
    }
    if (d < 10) return '${d.toStringAsFixed(1)}d';
    return '${d.round()}d';
  }

  String _formatElapsed(double d, int lastReviewedAt) {
    if (lastReviewedAt == 0) return 'just now';
    if (d < 1 / 24) return 'just now';
    if (d < 1) return '${(d * 24).round()}h ago';
    if (d < 10) return '${d.toStringAsFixed(1)}d ago';
    return '${d.round()}d ago';
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(color: c.onStrong),
        ),
        const SizedBox(height: 1),
        Text(
          value,
          style: theme.textTheme.labelLarge?.copyWith(
            color: c.onStrong,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _MemoryFieldPainter extends CustomPainter {
  _MemoryFieldPainter({
    required this.orbits,
    required this.rotation,
    required this.breath,
    required this.sweep,
    required this.showSweep,
    required this.colors,
    required this.labelStyle,
    required this.hintStyle,
    required this.textScaler,
    required this.selectedId,
  }) : nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;

  final List<OrbitalCard> orbits;
  final double rotation; // 0..1, repeats (60s)
  final double breath; // 0..1, repeats (3s)
  final double sweep; // 0..1, repeats (10s)
  final bool showSweep;
  final PfColors colors;
  final TextStyle labelStyle;
  final TextStyle hintStyle;
  final TextScaler textScaler;
  final String? selectedId;
  final int nowSeconds;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;
    final sweepAngle = sweep * 2 * math.pi;
    final orbitAngle = rotation * 2 * math.pi;
    final breathAngle = breath * 2 * math.pi;

    _drawRings(canvas, center, radius);
    if (showSweep) _drawRadarSweep(canvas, center, radius, sweepAngle);
    _drawCore(canvas, center);

    if (orbits.isEmpty) {
      _drawEmptyHint(canvas, center, size);
      return;
    }

    for (final o in orbits) {
      final hash = o.id.hashCode;
      final baseAngle = (hash % 360) * math.pi / 180;
      final worldAngle = baseAngle + orbitAngle;
      final r = _stabilityRadiusFactor(o.stability) * radius;
      final pos = Offset(
        center.dx + math.cos(worldAngle) * r,
        center.dy + math.sin(worldAngle) * r,
      );

      // Per-card desynced breath.
      final phase = (hash % 100) / 100;
      final localBreath = math.sin(breathAngle + phase * 2 * math.pi);
      final pulse = 1.0 + 0.12 * localBreath;

      // Sweep boost: 1.0 when the sweep line is on top of the card, fading
      // to 0 across the visible tail. Trailing only, like radar. The width
      // matches _drawRadarSweep's wedge so marks swell exactly while the
      // tail passes over them.
      final delta = _normAngle(sweepAngle - worldAngle);
      const sweepWidth = math.pi / 3; // 60° trail
      final sweepBoost = showSweep && delta < sweepWidth
          ? (1.0 - delta / sweepWidth)
          : 0.0;

      final base = 4.0 + math.log(o.stability.clamp(0.5, 365)) * 0.6;
      final dotR = base * pulse * (1 + 0.25 * sweepBoost);

      _drawRetrievabilityArc(
        canvas,
        pos,
        _orbRetrievability(o, nowSeconds),
        dotR,
      );
      if (o.id == selectedId) {
        // The picked mark wears a strong ring while the field is frozen.
        canvas.drawCircle(
          pos,
          dotR + 8,
          Paint()
            ..color = colors.focus
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      paintMemoryMark(canvas, pos, dotR, memoryMarkForLevel(o.level), colors);
    }
  }

  TextPainter _text(String text, TextStyle style, {double? maxWidth}) =>
      TextPainter(
        text: TextSpan(text: text, style: style),
        textAlign: TextAlign.center,
        textDirection: ui.TextDirection.ltr,
        textScaler: textScaler,
      )..layout(maxWidth: maxWidth ?? double.infinity);

  void _drawRings(Canvas canvas, Offset center, double radius) {
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = colors.lineStrong;

    for (var tier = 1; tier <= 5; tier++) {
      final r = _stabilityRadiusFactor(_stabilityForTierStart(tier)) * radius;
      canvas.drawCircle(center, r, ringPaint);
      // Label at about 4 o'clock so it stays out of the sweep's start.
      const labelAngle = 1.05; // about 60° below horizontal
      // A drawn star and the level number: the star is a shape, so it
      // never depends on the typeface having the glyph.
      final tp = _text('$tier', labelStyle.copyWith(color: colors.ink3));
      final star = tp.height * 0.36;
      final labelWidth = star * 2 + 2 + tp.width;
      final labelOffset = Offset(
        center.dx + math.cos(labelAngle) * r - labelWidth / 2,
        center.dy + math.sin(labelAngle) * r - tp.height / 2,
      );
      // A solid backdrop keeps the label legible over the ring.
      const pad = EdgeInsets.symmetric(horizontal: 3, vertical: 1);
      final rect = Rect.fromLTWH(
        labelOffset.dx - pad.left,
        labelOffset.dy - pad.top,
        labelWidth + pad.horizontal,
        tp.height + pad.vertical,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(PfRadius.sm)),
        Paint()..color = colors.panel,
      );
      canvas.drawPath(
        _starPath(
          Offset(labelOffset.dx + star, labelOffset.dy + tp.height / 2),
          star,
        ),
        Paint()..color = colors.ink3,
      );
      tp.paint(canvas, Offset(labelOffset.dx + star * 2 + 2, labelOffset.dy));
    }
  }

  void _drawRadarSweep(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
  ) {
    // Trailing wedge with an angular fade, so it reads like a radar sweep.
    // Drawn in a rotated canvas so the gradient's angles are constants:
    // a SweepGradient anchored at absolute angles clamps wrong whenever
    // the wedge straddles the 0° axis, flashing a second flat-bright
    // wedge once per loop.
    const wedge = math.pi / 3; // 60° tail
    final rect = Rect.fromCircle(center: Offset.zero, radius: radius * 0.95);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    // In rotated space the leading edge sits at 0°, the tail at -wedge,
    // which the gradient's [0, 2π) domain sees as [2π - wedge, 2π).
    canvas.drawArc(
      rect,
      -wedge,
      wedge,
      true,
      Paint()
        ..shader = SweepGradient(
          startAngle: 2 * math.pi - wedge,
          // endAngle stays at its 2π default: the leading edge.
          colors: [
            colors.ink.withOpacity(0),
            colors.ink.withOpacity(0.07),
          ],
        ).createShader(rect),
    );

    // Crisp leading line.
    canvas.drawLine(
      Offset.zero,
      Offset(radius * 0.95, 0),
      Paint()
        ..color = colors.ink.withOpacity(0.28)
        ..strokeWidth = 1.3,
    );
    canvas.restore();
  }

  double _stabilityForTierStart(int tier) {
    switch (tier) {
      case 1:
        return 0.5;
      case 2:
        return 3;
      case 3:
        return 7;
      case 4:
        return 14;
      case 5:
        return 30;
      default:
        return 0.5;
    }
  }

  void _drawCore(Canvas canvas, Offset center) {
    canvas.drawCircle(center, 12, Paint()..color = colors.control);
    canvas.drawCircle(center, 4, Paint()..color = colors.ink);
  }

  /// Thin ring around the mark: a full circle when recall is certain,
  /// shrinking to a sliver as the memory fades.
  void _drawRetrievabilityArc(
    Canvas canvas,
    Offset pos,
    double retrievability,
    double dotR,
  ) {
    final rect = Rect.fromCircle(center: pos, radius: dotR + 5);
    final r = retrievability.clamp(0.0, 1.0);
    final paint = Paint()
      ..color = colors.ink3
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * r, false, paint);
  }

  /// Returns the smallest positive angle between two angles in [0, 2π).
  double _normAngle(double delta) {
    var d = delta % (2 * math.pi);
    if (d < 0) d += 2 * math.pi;
    return d;
  }

  void _drawEmptyHint(Canvas canvas, Offset center, Size size) {
    final tp = _text(
      'Review a card to see your memory field come alive.',
      hintStyle.copyWith(color: colors.ink3),
      maxWidth: size.width * 0.7,
    );
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy + 40),
    );
  }

  @override
  bool shouldRepaint(covariant _MemoryFieldPainter old) =>
      old.rotation != rotation ||
      old.breath != breath ||
      old.sweep != sweep ||
      old.showSweep != showSweep ||
      old.orbits != orbits ||
      old.colors != colors ||
      old.labelStyle != labelStyle ||
      old.textScaler != textScaler ||
      old.selectedId != selectedId;
}
