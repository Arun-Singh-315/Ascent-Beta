import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';

/// The one "done" mark. Open, it is a fine ring. Done, it is a soft matte
/// disc in the meaning colour with a thin hand-drawn stroke that draws
/// itself in. Never a solid, shiny badge.
class AscentTick extends StatelessWidget {
  const AscentTick({
    super.key,
    required this.done,
    this.size = 22,
    this.color,
    this.idleColor,
    this.child,
  });

  final bool done;
  final double size;

  /// The done colour; success by default.
  final Color? color;

  /// The ring while open; a quiet label colour by default.
  final Color? idleColor;

  /// Shown inside the ring while open (a small clock, for example).
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final ink = color ?? t.success;
    final still = MediaQuery.disableAnimationsOf(context);
    final duration = Duration(milliseconds: still ? 0 : 250);
    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: ink.withValues(alpha: done ? .16 : 0),
        border: Border.all(
          color: done
              ? ink.withValues(alpha: .28)
              : idleColor ?? t.labelTertiary.withValues(alpha: .75),
          width: size < 16 ? 1 : 1.4,
        ),
      ),
      child: done ? TickStroke(size: size * .56, color: ink) : child,
    );
  }
}

/// The thin check stroke itself, drawn in from left to right.
class TickStroke extends StatelessWidget {
  const TickStroke({super.key, required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 250,
    ),
    curve: Curves.easeOutCubic,
    builder: (_, p, _) =>
        CustomPaint(size: Size.square(size), painter: _StrokePainter(p, color)),
  );
}

class _StrokePainter extends CustomPainter {
  const _StrokePainter(this.progress, this.color);
  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final path = Path()
      ..moveTo(s * .10, s * .54)
      ..lineTo(s * .39, s * .82)
      ..lineTo(s * .92, s * .20);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = (s * .145).clamp(1.1, 2.2)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_StrokePainter old) =>
      old.progress != progress || old.color != color;
}
