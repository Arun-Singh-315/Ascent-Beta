import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/services/haptics.dart';
import '../../shared/widgets/ascent_press_feedback.dart';

/// A sculpted glass hydration vessel with animated dual-layer sine waves that
/// rise and slosh gently whenever [fill] changes, then settle cleanly to rest
/// (zero idle CPU drain, safe for `pumpAndSettle`).
///
/// Features:
/// - Subtle vertical glass specular highlight & outer rim
/// - Minimal graduation ticks (`25%`, `50%`, `75%`)
/// - Optional dashed [paceFraction] marker showing steady waking-hours target
/// - Color smoothly shifts from `t.water` to `t.success` once the goal is met
/// - Optional tap-to-pour interaction with spring squish feedback
class LiquidVessel extends StatefulWidget {
  const LiquidVessel({
    super.key,
    required this.fill,
    this.width = 96,
    this.height = 132,
    this.paceFraction,
    this.goalMet = false,
    this.centerLabel,
    this.centerSublabel,
    this.onTap,
    this.semanticLabel,
    this.compact = false,
  });

  final double fill;
  final double width;
  final double height;

  /// Expected steady-pace fraction (0..1) drawn as a crisp horizontal tick.
  final double? paceFraction;
  final bool goalMet;
  final String? centerLabel;
  final String? centerSublabel;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool compact;

  @override
  State<LiquidVessel> createState() => _LiquidVesselState();
}

class _LiquidVesselState extends State<LiquidVessel>
    with SingleTickerProviderStateMixin {
  late AnimationController _wave;
  late double _fromFill;
  late double _toFill;

  @override
  void initState() {
    super.initState();
    _fromFill = 0;
    _toFill = widget.fill.clamp(0.0, 1.0);
    _wave = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_wave.isCompleted && !_wave.isAnimating) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _fromFill = _toFill;
        _wave.value = 1;
      } else {
        _wave.forward(from: 0);
      }
    }
  }

  @override
  void didUpdateWidget(covariant LiquidVessel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.fill.clamp(0.0, 1.0);
    if ((next - _toFill).abs() > 0.002) {
      final currentAnimated =
          _fromFill +
          (_toFill - _fromFill) * Curves.easeOutCubic.transform(_wave.value);
      _fromFill = currentAnimated;
      _toFill = next;
      if (MediaQuery.disableAnimationsOf(context)) {
        _fromFill = _toFill;
        _wave.value = 1;
      } else {
        _wave.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final liquidBase = widget.goalMet ? t.success : t.water;
    final radius = widget.compact ? 14.0 : 24.0;

    final vessel = AnimatedBuilder(
      animation: _wave,
      builder: (_, _) {
        final progress = Curves.easeOutCubic.transform(_wave.value);
        final level = (_fromFill + (_toFill - _fromFill) * progress).clamp(
          0.0,
          1.0,
        );
        // Gentle finite slosh amplitude that settles smoothly to a calm meniscus.
        final settle = 1.0 - Curves.easeOut.transform(_wave.value);
        final phase = _wave.value * math.pi * 2.6;
        final amp = widget.compact ? 2.2 + 2.5 * settle : 3.0 + 4.8 * settle;

        return SizedBox(
          width: widget.width,
          height: widget.height,
          child: CustomPaint(
            painter: _LiquidVesselPainter(
              level: level,
              phase: phase,
              amplitude: level <= 0.01 ? 0 : amp,
              paceFraction: widget.paceFraction?.clamp(0.0, 1.0),
              radius: radius,
              liquidColor: liquidBase,
              glassFill: isDark
                  ? t.recessed.withValues(alpha: 0.72)
                  : t.recessed.withValues(alpha: 0.55),
              rimColor: isDark
                  ? t.label.withValues(alpha: 0.16)
                  : t.label.withValues(alpha: 0.10),
              tickColor: t.labelTertiary.withValues(alpha: 0.35),
              paceColor: t.label.withValues(alpha: 0.55),
              isDark: isDark,
              compact: widget.compact,
            ),
            child: widget.centerLabel == null
                ? null
                : Center(
                    child: Padding(
                      padding: EdgeInsets.all(widget.compact ? 4 : 10),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.centerLabel!,
                              style:
                                  AscentTextStyles.tabular(
                                    widget.compact
                                        ? AscentTextStyles.label
                                        : AscentTextStyles.greeting,
                                  ).copyWith(
                                    color: level > 0.54 ? t.onAction : t.label,
                                    fontWeight: FontWeight.w700,
                                    shadows: level > 0.54
                                        ? [
                                            Shadow(
                                              color: Colors.black.withValues(
                                                alpha: 0.18,
                                              ),
                                              blurRadius: 6,
                                            ),
                                          ]
                                        : null,
                                  ),
                            ),
                            if (widget.centerSublabel != null)
                              Text(
                                widget.centerSublabel!,
                                style: AscentTextStyles.meta.copyWith(
                                  color: level > 0.44
                                      ? t.onAction.withValues(alpha: 0.9)
                                      : t.labelSecondary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        );
      },
    );

    if (widget.onTap == null) {
      return widget.semanticLabel == null
          ? vessel
          : Semantics(label: widget.semanticLabel, child: vessel);
    }

    return Semantics(
      button: true,
      label: widget.semanticLabel ?? 'Add a glass of water',
      child: AscentPressFeedback(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            AscentHaptics.lightImpact();
            widget.onTap!();
          },
          child: vessel,
        ),
      ),
    );
  }
}

class _LiquidVesselPainter extends CustomPainter {
  const _LiquidVesselPainter({
    required this.level,
    required this.phase,
    required this.amplitude,
    required this.paceFraction,
    required this.radius,
    required this.liquidColor,
    required this.glassFill,
    required this.rimColor,
    required this.tickColor,
    required this.paceColor,
    required this.isDark,
    required this.compact,
  });

  final double level;
  final double phase;
  final double amplitude;
  final double? paceFraction;
  final double radius;
  final Color liquidColor;
  final Color glassFill;
  final Color rimColor;
  final Color tickColor;
  final Color paceColor;
  final bool isDark;
  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));

    // Glass cavity background.
    canvas.drawRRect(rrect, Paint()..color = glassFill);

    canvas.save();
    canvas.clipRRect(rrect);

    if (level > 0.005) {
      final baseY = size.height * (1.0 - level);

      // Back translucent wave for depth.
      final backWave = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width; x += 2) {
        final nx = x / size.width;
        final y =
            baseY +
            math.sin(nx * math.pi * 2.0 + phase + 1.35) * (amplitude * 0.85) -
            (compact ? 1.5 : 2.5);
        backWave.lineTo(x, y);
      }
      backWave
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(
        backWave,
        Paint()..color = liquidColor.withValues(alpha: isDark ? 0.42 : 0.36),
      );

      // Front primary wave with vertical water-depth gradient.
      final frontWave = Path()..moveTo(0, size.height);
      for (var x = 0.0; x <= size.width; x += 2) {
        final nx = x / size.width;
        final y = baseY + math.sin(nx * math.pi * 2.0 + phase) * amplitude;
        frontWave.lineTo(x, y);
      }
      frontWave
        ..lineTo(size.width, size.height)
        ..close();

      final topTone = Color.lerp(
        liquidColor,
        Colors.white,
        isDark ? 0.14 : 0.22,
      )!;
      final bottomTone = Color.lerp(
        liquidColor,
        Colors.black,
        isDark ? 0.18 : 0.10,
      )!;
      canvas.drawPath(
        frontWave,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [topTone, liquidColor, bottomTone],
          ).createShader(Rect.fromLTWH(0, baseY - 6, size.width, size.height)),
      );

      // Crisp specular meniscus highlight along the front wave crest.
      final crest = Path();
      for (var x = 0.0; x <= size.width; x += 2) {
        final nx = x / size.width;
        final y = baseY + math.sin(nx * math.pi * 2.0 + phase) * amplitude;
        if (x == 0) {
          crest.moveTo(x, y);
        } else {
          crest.lineTo(x, y);
        }
      }
      canvas.drawPath(
        crest,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = compact ? 1.2 : 1.8,
      );
    }

    // Minimal glass graduation ticks (left edge).
    if (!compact) {
      final tickPaint = Paint()
        ..color = tickColor
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      for (final f in const [0.25, 0.5, 0.75]) {
        final y = size.height * (1.0 - f);
        canvas.drawLine(Offset(8, y), Offset(f == 0.5 ? 20 : 14, y), tickPaint);
      }
    }

    // Subtle vertical glass reflection streak.
    final shine = Rect.fromLTWH(
      compact ? 6 : 11,
      compact ? 8 : 14,
      compact ? 3.5 : 6.0,
      size.height - (compact ? 16 : 28),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(shine, const Radius.circular(999)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: isDark ? 0.16 : 0.42),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(shine),
    );

    // Expected steady-pace line (if active).
    if (paceFraction != null && paceFraction! > 0.03 && paceFraction! < 0.99) {
      final py = size.height * (1.0 - paceFraction!);
      final pPaint = Paint()
        ..color = paceColor
        ..strokeWidth = compact ? 1.2 : 1.5
        ..strokeCap = StrokeCap.round;
      var x = 4.0;
      while (x < size.width - 4) {
        canvas.drawLine(
          Offset(x, py),
          Offset(math.min(x + 4, size.width - 4), py),
          pPaint,
        );
        x += 8;
      }
    }

    canvas.restore();

    // Crisp glass outer rim.
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = rimColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = compact ? 1.0 : 1.25,
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidVesselPainter old) =>
      old.level != level ||
      old.phase != phase ||
      old.amplitude != amplitude ||
      old.paceFraction != paceFraction ||
      old.liquidColor != liquidColor ||
      old.glassFill != glassFill ||
      old.isDark != isDark;
}

/// Bespoke horizontal hydration progress bar showing an animated liquid fill
/// and a vertical steady-pace marker tick for the current waking hour.
class WaterPaceBar extends StatelessWidget {
  const WaterPaceBar({
    super.key,
    required this.progress,
    required this.expectedFraction,
    required this.goalMet,
    this.height = 8,
  });

  final double progress;
  final double expectedFraction;
  final bool goalMet;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final clamped = progress.clamp(0.0, 1.0);
    final expected = expectedFraction.clamp(0.0, 1.0);
    final fillColor = goalMet ? t.success : t.water;
    final reduce = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth;
        final markerX = (w * expected).clamp(3.0, math.max(3.0, w - 3.0));
        return SizedBox(
          height: height + 6,
          child: Stack(
            alignment: Alignment.centerLeft,
            clipBehavior: Clip.none,
            children: [
              // Track.
              Container(
                height: height,
                width: w,
                decoration: BoxDecoration(
                  color: t.recessed,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              // Animated liquid fill.
              AnimatedContainer(
                duration: Duration(milliseconds: reduce ? 0 : 480),
                curve: Curves.easeOutCubic,
                height: height,
                width: w * clamped,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: LinearGradient(
                    colors: [
                      Color.lerp(fillColor, Colors.white, 0.14)!,
                      fillColor,
                    ],
                  ),
                ),
              ),
              // Steady-pace tick marker.
              if (expected > 0.04 && expected < 0.99 && !goalMet)
                Positioned(
                  left: markerX - 1.25,
                  top: 0,
                  bottom: 0,
                  child: Container(
                    width: 2.5,
                    decoration: BoxDecoration(
                      color: t.label.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
