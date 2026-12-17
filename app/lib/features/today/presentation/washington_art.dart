// lib/features/today/presentation/washington_art.dart
//
// The picture at the top of "Today in Washington": a building at sunrise,
// drawn in code. It is always there the moment the card is (no file to
// load or decode), it looks the same in both themes' colours, and it shows
// a place rather than a person, so the lead card never features a
// politician.
//
//   - laws and bills: a domed capitol, for Congress;
//   - executive actions: a columned hall, for the executive branch.
//
// Both are generic buildings, not drawings of any real one.

import 'package:flutter/material.dart';

import '../../shared/widgets/pf/pf_kit.dart';
import '../domain/washington_story.dart';

class WashingtonArt extends StatelessWidget {
  const WashingtonArt({required this.kind, this.height = 168, super.key});

  final WashingtonKind kind;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = context.pf;
    return RepaintBoundary(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: WashingtonArtPainter(
            kind: kind,
            sky: c.accentSoft,
            sun: c.accent,
            building: c.ink,
          ),
        ),
      ),
    );
  }
}

class WashingtonArtPainter extends CustomPainter {
  const WashingtonArtPainter({
    required this.kind,
    required this.sky,
    required this.sun,
    required this.building,
  });

  final WashingtonKind kind;
  final Color sky;
  final Color sun;
  final Color building;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // Nothing is drawn outside the picture's own box.
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = sky);

    final ground = h - 14;
    // The card's labels sit over the top of the picture; the building stays
    // below them.
    const labels = 46.0;
    final dome = kind != WashingtonKind.executive;
    // Each building is drawn on a grid of units; the unit is as large as
    // fits both the card's width and the room above the ground.
    final tall = dome ? 76.0 : 58.0;
    final u = [w * (dome ? 0.62 : 0.56) / 100, (ground - labels) / tall]
        .reduce((a, b) => a < b ? a : b);
    final left = (w - 100 * u) / 2;
    Rect r(double x0, double y0, double x1, double y1) => Rect.fromLTRB(
          left + x0 * u,
          ground + y0 * u,
          left + x1 * u,
          ground + y1 * u,
        );
    Offset p(double x, double y) => Offset(left + x * u, ground + y * u);

    // The sun rises behind the building, with a soft halo that stays above
    // the ground line.
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(0, 0, w, ground));
    final sunCentre = Offset(w / 2, ground - tall * u * 0.56);
    final radius = tall * u * 0.5;
    canvas.drawCircle(
      sunCentre,
      radius * 1.55,
      Paint()..color = sun.withOpacity(0.16),
    );
    canvas.drawCircle(
      sunCentre,
      radius * 1.22,
      Paint()..color = sun.withOpacity(0.22),
    );
    canvas.drawCircle(sunCentre, radius, Paint()..color = sun);
    canvas.restore();

    final ink = Paint()
      ..color = Color.alphaBlend(building.withOpacity(0.9), sky);
    final gap = Paint()..color = sky;

    if (dome) {
      // Steps, the two wings and their roof line.
      canvas.drawRect(r(0, -3, 100, 0), ink);
      canvas.drawRect(r(6, -6, 94, -3), ink);
      canvas.drawRect(r(8, -22, 92, -6), ink);
      canvas.drawRect(r(7, -24, 93, -22), ink);
      // The centre block and its pediment.
      canvas.drawRect(r(34, -30, 66, -6), ink);
      canvas.drawPath(
        Path()
          ..moveTo(p(33, -30).dx, p(33, -30).dy)
          ..lineTo(p(67, -30).dx, p(67, -30).dy)
          ..lineTo(p(50, -37).dx, p(50, -37).dy)
          ..close(),
        ink,
      );
      // The drum, the dome, the lantern and its spire.
      canvas.drawRect(r(38, -47, 62, -30), ink);
      canvas.drawRect(r(36, -49, 64, -47), ink);
      canvas.drawArc(r(37, -66, 63, -32), 3.14159, 3.14159, true, ink);
      canvas.drawRect(r(47.5, -70, 52.5, -63), ink);
      canvas.drawPath(
        Path()
          ..moveTo(p(47.5, -70).dx, p(47.5, -70).dy)
          ..lineTo(p(52.5, -70).dx, p(52.5, -70).dy)
          ..lineTo(p(50, -76).dx, p(50, -76).dy)
          ..close(),
        ink,
      );
      // Columns: light gaps cut into the wings and the drum.
      for (var x = 12.0; x < 31; x += 4) {
        canvas.drawRect(r(x, -20, x + 1.4, -8), gap);
        canvas.drawRect(r(100 - x - 1.4, -20, 100 - x, -8), gap);
      }
      for (var x = 40.5; x < 60; x += 3) {
        canvas.drawRect(r(x, -45, x + 1, -32), gap);
      }
      for (var x = 38.0; x < 62; x += 4) {
        canvas.drawRect(r(x, -27, x + 1.4, -8), gap);
      }
    } else {
      // Steps, six columns, the beam above them and the pediment.
      canvas.drawRect(r(0, -3, 100, 0), ink);
      canvas.drawRect(r(5, -6, 95, -3), ink);
      canvas.drawRect(r(10, -9, 90, -6), ink);
      for (final x in [16.0, 28.0, 40.0, 54.0, 66.0, 78.0]) {
        canvas.drawRect(r(x, -36, x + 6, -9), ink);
        canvas.drawRect(r(x - 1, -38, x + 7, -36), ink);
      }
      canvas.drawRect(r(12, -44, 88, -38), ink);
      canvas.drawPath(
        Path()
          ..moveTo(p(10, -44).dx, p(10, -44).dy)
          ..lineTo(p(90, -44).dx, p(90, -44).dy)
          ..lineTo(p(50, -58).dx, p(50, -58).dy)
          ..close(),
        ink,
      );
      canvas.drawRect(r(14, -42.5, 86, -41.5), gap);
    }

    // The ground line.
    canvas.drawRect(
      Rect.fromLTRB(0, ground, w, ground + 2),
      Paint()..color = building.withOpacity(0.22),
    );
  }

  @override
  bool shouldRepaint(WashingtonArtPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.sky != sky ||
      oldDelegate.sun != sun ||
      oldDelegate.building != building;
}
