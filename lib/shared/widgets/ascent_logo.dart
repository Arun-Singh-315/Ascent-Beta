import 'package:ascent/app/theme/surface_tokens.dart';
import 'package:ascent/shared/widgets/app_surfaces.dart';
import 'package:flutter/material.dart';

import '../../app/theme/calm_blue_palette.dart';

/// The official Ascent logo widget.
/// Renders the "Dawn peak" mark on a navy squircle. Painted in code, so it is crisp at any size;
/// the launcher icon in assets/icon is the same drawing.
class AscentLogo extends StatelessWidget {
  final double size;
  final double? borderRadius;
  final bool showBorder;
  final bool showShadow;

  const AscentLogo({
    super.key,
    this.size = 72,
    this.borderRadius,
    this.showBorder = true,
    this.showShadow = true,
  });

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? (size * 0.26);

    return AppCard(
      width: size,
      height: size,
      nightDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: showBorder
            ? Border.all(
                color: CalmBluePalette.logoPeak.withValues(alpha: 0.12),
                width: AppBorderScale.w1point0,
              )
            : null,
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: CalmBluePalette.logoPeak.withValues(alpha: 0.18),
                  blurRadius: size * 0.25,
                  offset: Offset(0, size * 0.08),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: CustomPaint(
          size: Size.square(size),
          painter: const AscentMarkPainter(),
        ),
      ),
    );
  }
}

/// The mark on its dawn tile, in a 1024-unit box (the same drawing as
/// scripts/draw_logo.py): a sky → mint → peach wash, the sun rising behind
/// the summit, a small first step and a bold blue peak.
class AscentMarkPainter extends CustomPainter {
  const AscentMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide / 1024;
    Offset p(double x, double y) => Offset(x * u, y * u);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            CalmBluePalette.logoSky,
            CalmBluePalette.logoMint,
            CalmBluePalette.logoPeach,
          ],
        ).createShader(Offset.zero & size),
    );
    final sun = Rect.fromCircle(center: p(650, 330), radius: 158 * u);
    canvas.drawOval(
      sun,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [CalmBluePalette.logoSunTop, CalmBluePalette.logoSunBottom],
        ).createShader(sun),
    );
    Paint line(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * u
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawLine(
      p(210, 820),
      p(330, 640),
      line(CalmBluePalette.logoStep, 96),
    );
    canvas.drawPath(
      Path()
        ..moveTo(p(330, 820).dx, p(330, 820).dy)
        ..lineTo(p(470, 300).dx, p(470, 300).dy)
        ..lineTo(p(790, 820).dx, p(790, 820).dy),
      line(CalmBluePalette.logoPeak, 120),
    );
  }

  @override
  bool shouldRepaint(AscentMarkPainter old) => false;
}
