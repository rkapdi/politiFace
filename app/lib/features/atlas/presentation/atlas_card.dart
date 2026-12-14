import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/haptics/pf_haptics.dart';
import '../../shared/widgets/card_avatar.dart';
import '../../shared/widgets/pf/pf_kit.dart';
import '../data/atlas_data_provider.dart';

/// One face-card tile inside an [AtlasBranch]: a raised tile holding the
/// politician's portrait with a mastery ring around it (0..1 fill), the
/// name and the role. A card whose node is not unlocked yet is muted and
/// carries a padlock badge.
///
/// Tap opens the politician's detail page. The Atlas itself is read-only.
class AtlasCard extends StatelessWidget {
  const AtlasCard({required this.data, super.key});

  final AtlasCardData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.pf;
    // Locked cards step one ink role down as a "you haven't studied this"
    // hint. Both steps stay readable on the tile.
    final nameColor = data.isLocked ? c.ink2 : c.ink;
    final roleColor = data.isLocked ? c.ink3 : c.ink2;

    return Material(
      color: c.raised,
      borderRadius: BorderRadius.circular(PfRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // Atlas is a library: every card opens its detail page regardless
        // of lock status. The lock badge stays as a "you haven't studied
        // this yet" signal but never blocks looking it up.
        onTap: () {
          PfHaptics.tap();
          context.go('/politician/${data.cardId}');
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            PfSpace.md,
            PfSpace.lg,
            PfSpace.md,
            PfSpace.lg,
          ),
          child: Column(
            children: [
              _PortraitWithRing(
                photoUrl: data.photoUrl,
                lqipBase64: data.lqipBase64,
                name: data.name,
                masteryFraction: data.masteryFraction,
                isLocked: data.isLocked,
              ),
              const SizedBox(height: PfSpace.md),
              Text(
                data.name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(color: nameColor),
              ),
              const SizedBox(height: 2),
              Text(
                data.title,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: roleColor),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PortraitWithRing extends StatelessWidget {
  const _PortraitWithRing({
    required this.photoUrl,
    required this.lqipBase64,
    required this.name,
    required this.masteryFraction,
    required this.isLocked,
  });

  final String? photoUrl;
  final String? lqipBase64;
  final String name;
  final double masteryFraction;
  final bool isLocked;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    const radius = 36.0;
    const ringStroke = 3.5;
    const size = (radius + ringStroke + 2) * 2;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Mastery ring, drawn outside the avatar. The arc's length
          // carries the mastery; every branch uses the same colours.
          CustomPaint(
            size: const Size(size, size),
            painter: _MasteryRingPainter(
              fraction: masteryFraction,
              color: isLocked ? c.lineStrong : c.progress,
              trackColor: c.control,
              stroke: ringStroke,
            ),
          ),
          // Avatar, desaturated when locked.
          ColorFiltered(
            colorFilter: isLocked
                ? const ColorFilter.matrix([
                    0.2126, 0.7152, 0.0722, 0, 0,
                    0.2126, 0.7152, 0.0722, 0, 0,
                    0.2126, 0.7152, 0.0722, 0, 0,
                    0,      0,      0,      1, 0,
                  ])
                : const ColorFilter.matrix([
                    1, 0, 0, 0, 0,
                    0, 1, 0, 0, 0,
                    0, 0, 1, 0, 0,
                    0, 0, 0, 1, 0,
                  ]),
            child: CardAvatar(
              name: name,
              radius: radius,
              photoUrl: photoUrl,
              lqipBase64: lqipBase64,
            ),
          ),
          // Padlock badge for locked cards.
          if (isLocked)
            Positioned(
              bottom: 0,
              right: 4,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: c.strong,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.raised, width: 1.5),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.lock_rounded,
                  size: 11,
                  color: c.onStrong,
                  semanticLabel: 'Not unlocked yet',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Custom-paints the mastery ring around the avatar. Single arc, clamped
/// to [0, 1]. Track is the quiet control fill; the arc is the progress
/// colour.
class _MasteryRingPainter extends CustomPainter {
  _MasteryRingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
    required this.stroke,
  });

  final double fraction;
  final Color color;
  final Color trackColor;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide / 2) - stroke / 2 - 1;

    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawCircle(center, radius, track);

    final f = fraction.clamp(0.0, 1.0);
    if (f <= 0) return;

    final fg = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2, // start at top
      f * 2 * math.pi,
      false,
      fg,
    );
  }

  @override
  bool shouldRepaint(covariant _MasteryRingPainter old) => old.fraction != fraction ||
        old.color != color ||
        old.trackColor != trackColor ||
        old.stroke != stroke;
}
