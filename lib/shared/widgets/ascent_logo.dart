import 'package:flutter/material.dart';

/// The official Ascent logo widget.
/// Renders the minimal black & white geometric Ascent peak on an obsidian
/// squircle — matching `assets/icon/app_icon.png` and all launcher icons.
///
/// Set [foregroundOnly] to `true` to draw only the crisp peak mark (for example
/// over glass or dark chrome).
class AscentLogo extends StatelessWidget {
  final double size;
  final double? borderRadius;
  final bool showBorder;
  final bool showShadow;
  final bool foregroundOnly;
  final Color? color;

  const AscentLogo({
    super.key,
    this.size = 72,
    this.borderRadius,
    this.showBorder = true,
    this.showShadow = true,
    this.foregroundOnly = false,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    if (foregroundOnly) {
      return SizedBox.square(
        dimension: size,
        child: CustomPaint(
          size: Size.square(size),
          painter: AscentMarkPainter(
            foregroundOnly: true,
            peakColor: color ?? const Color(0xFFF2F2F6),
          ),
        ),
      );
    }

    final radius = borderRadius ?? (size * 0.24);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: showBorder
            ? Border.all(
                color: Colors.white.withValues(alpha: isDark ? 0.16 : 0.12),
                width: 1,
              )
            : null,
        boxShadow: showShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.20),
                  blurRadius: size * 0.24,
                  offset: Offset(0, size * 0.08),
                ),
              ]
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(
        size: Size.square(size),
        painter: AscentMarkPainter(
          peakColor: color ?? const Color(0xFFF2F2F6),
        ),
      ),
    );
  }
}

/// The minimal iOS-style Ascent peak mark in a 1024-unit box (matching
/// `assets/icon/app_icon.png` and `assets/images/logo.svg`).
class AscentMarkPainter extends CustomPainter {
  const AscentMarkPainter({
    this.foregroundOnly = false,
    this.peakColor = const Color(0xFFF2F2F6),
  });

  final bool foregroundOnly;
  final Color peakColor;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide / 1024;
    Offset p(double x, double y) => Offset(x * u, y * u);

    if (!foregroundOnly) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(0.0, -0.08),
            radius: 0.78,
            colors: [
              Color(0xFF191D24),
              Color(0xFF0C0E13),
              Color(0xFF060709),
            ],
            stops: [0.0, 0.56, 1.0],
          ).createShader(Offset.zero & size),
      );
    }

    // Smooth geometric peak matching assets/icon/app_icon.png.
    final path = Path()
      ..moveTo(p(484, 314).dx, p(484, 314).dy)
      ..quadraticBezierTo(p(512, 260).dx, p(512, 260).dy, p(540, 314).dx, p(540, 314).dy)
      ..lineTo(p(748, 704).dx, p(748, 704).dy)
      ..quadraticBezierTo(p(762, 737).dx, p(762, 737).dy, p(724, 737).dx, p(724, 737).dy)
      ..lineTo(p(632, 737).dx, p(632, 737).dy)
      ..lineTo(p(536, 558).dx, p(536, 558).dy)
      ..quadraticBezierTo(p(512, 514).dx, p(512, 514).dy, p(488, 558).dx, p(488, 558).dy)
      ..lineTo(p(392, 737).dx, p(392, 737).dy)
      ..lineTo(p(300, 737).dx, p(300, 737).dy)
      ..quadraticBezierTo(p(262, 737).dx, p(262, 737).dy, p(276, 704).dx, p(276, 704).dy)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = peakColor
        ..style = PaintingStyle.fill
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant AscentMarkPainter old) =>
      old.foregroundOnly != foregroundOnly || old.peakColor != peakColor;
}
