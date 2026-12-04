import 'package:ascent/app/theme/surface_tokens.dart';
import 'package:ascent/shared/widgets/app_surfaces.dart';
import 'package:flutter/material.dart';

import '../../app/theme/calm_blue_palette.dart';

/// The official Ascent logo widget.
/// Renders the "Rising steps" mark (three bars climbing) on a
/// midnight-blue squircle. Painted in code, so it is crisp at any size;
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

/// The mark on its midnight tile, in a 100-unit box (see
/// assets/icon/app_icon.prompt.txt).
class AscentMarkPainter extends CustomPainter {
  const AscentMarkPainter();

  static const _bars = [
    (24.0, 55.5, CalmBluePalette.logoBarLow),
    (43.0, 40.5, CalmBluePalette.logoBarMid),
    (62.0, 24.5, CalmBluePalette.logoBarHigh),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide / 100;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = CalmBluePalette.logoBg,
    );
    for (final (x, top, color) in _bars) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          x * u,
          top * u,
          (x + 14) * u,
          75.5 * u,
          Radius.circular(7 * u),
        ),
        Paint()
          ..color = color
          ..isAntiAlias = true,
      );
    }
  }

  @override
  bool shouldRepaint(AscentMarkPainter old) => false;
}
