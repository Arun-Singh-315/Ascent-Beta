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
                color: AppPalette.white.withValues(alpha: 0.12),
                width: AppBorderScale.w1point0,
              )
            : null,
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: AppPalette.black.withValues(alpha: 0.35),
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

/// The mark on its dusk tile, in a 1024-unit box (see
/// assets/icon/app_icon.prompt.txt): a small first step, an open A for
/// the peak, and the sun just past the summit with a soft glow.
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
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [CalmBluePalette.logoBgTop, CalmBluePalette.logoBgBottom],
        ).createShader(Offset.zero & size),
    );
    final sun = p(668, 282);
    canvas.drawCircle(
      sun,
      170 * u,
      Paint()
        ..color = CalmBluePalette.logoSun.withValues(alpha: .19)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 70 * u),
    );
    canvas.drawCircle(sun, 54 * u, Paint()..color = CalmBluePalette.logoSun);
    Paint line(Color c, double w) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * u
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    canvas.drawPath(
      Path()
        ..moveTo(p(262, 756).dx, p(262, 756).dy)
        ..lineTo(p(376, 596).dx, p(376, 596).dy)
        ..lineTo(p(430, 666).dx, p(430, 666).dy),
      line(CalmBluePalette.logoStep, 84),
    );
    canvas.drawPath(
      Path()
        ..moveTo(p(400, 760).dx, p(400, 760).dy)
        ..lineTo(p(560, 420).dx, p(560, 420).dy)
        ..lineTo(p(760, 760).dx, p(760, 760).dy),
      line(CalmBluePalette.logoPeak, 96),
    );
  }

  @override
  bool shouldRepaint(AscentMarkPainter old) => false;
}
