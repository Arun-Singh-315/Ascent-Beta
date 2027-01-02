import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';

/// Flagship Home v12 Hero centerpiece:
/// - **Concentric Tri-Metric Momentum Ring** (`Plan · Water · Care`) inspired
///   by Apple Fitness — one calm visual heartbeat for the whole day.
/// - **Dynamic Context Capsule** (Arc / Dynamic-Island DNA) spotlighting the
///   single most important live action (`DUE · Care`, `NOW · Task`, `NEXT`, or
///   `Clear runway · Plan today`).
class HomeMomentumHero extends StatelessWidget {
  const HomeMomentumHero({
    super.key,
    required this.planDone,
    required this.planTotal,
    required this.waterMl,
    required this.waterGoalMl,
    required this.careDone,
    required this.careTotal,
    required this.contextEyebrow,
    required this.contextTitle,
    required this.contextSubtitle,
    required this.contextAccent,
    required this.onTapContext,
    required this.onTapRing,
    this.showCare = true,
  });

  final int planDone;
  final int planTotal;
  final int waterMl;
  final int waterGoalMl;
  final int careDone;
  final int careTotal;
  final bool showCare;

  final String contextEyebrow;
  final String contextTitle;
  final String contextSubtitle;
  final Color contextAccent;
  final VoidCallback onTapContext;
  final VoidCallback onTapRing;

  double get _planFrac =>
      planTotal <= 0 ? 0.0 : (planDone / planTotal).clamp(0.0, 1.0);
  double get _waterFrac =>
      waterGoalMl <= 0 ? 0.0 : (waterMl / waterGoalMl).clamp(0.0, 1.0);
  double get _careFrac =>
      careTotal <= 0 ? 0.0 : (careDone / careTotal).clamp(0.0, 1.0);

  int get _overallPercent {
    final parts = <double>[
      if (planTotal > 0) _planFrac,
      if (waterGoalMl > 0) _waterFrac,
      if (showCare && careTotal > 0) _careFrac,
    ];
    if (parts.isEmpty) return 0;
    final avg = parts.reduce((a, b) => a + b) / parts.length;
    return (avg * 100).round().clamp(0, 100);
  }

  @override
  Widget build(BuildContext context) {
    final pct = _overallPercent;
    final waterL = (waterMl / 1000).toStringAsFixed(1);

    return Container(
      key: const ValueKey('home_momentum_hero'),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: CalmBluePalette.glassHeaderPanelFill,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: CalmBluePalette.glassHeaderRimDark),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Concentric Tri-Metric Momentum Ring
          Semantics(
            button: true,
            label:
                'Daily momentum $pct percent. Plan $planDone of $planTotal, Water $waterL litres.',
            child: InkWell(
              key: const ValueKey('home_momentum_ring'),
              borderRadius: BorderRadius.circular(999),
              onTap: () {
                AscentHaptics.selectionClick();
                onTapRing();
              },
              child: SizedBox(
                width: 72,
                height: 72,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: 1),
                      duration: Duration(
                        milliseconds: MediaQuery.disableAnimationsOf(context)
                            ? 0
                            : 520,
                      ),
                      curve: Curves.easeOutCubic,
                      builder: (_, p, _) => CustomPaint(
                        size: const Size.square(72),
                        painter: _TriRingPainter(
                          outer: _planFrac * p,
                          middle: _waterFrac * p,
                          inner: (showCare ? _careFrac : _planFrac) * p,
                          outerColor: CalmBluePalette.ringThings,
                          middleColor: CalmBluePalette.ringWater,
                          innerColor: CalmBluePalette.glassStatusReady,
                          trackColor: CalmBluePalette.summaryTrack,
                        ),
                      ),
                    ),
                    Text(
                      '$pct%',
                      style: AscentTextStyles.tabular(AscentTextStyles.caption)
                          .copyWith(
                            color: CalmBluePalette.glassHeaderInk,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Dynamic Context Capsule (single most actionable item right now)
          Expanded(
            child: InkWell(
              key: const ValueKey('home_context_capsule'),
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                AscentHaptics.selectionClick();
                onTapContext();
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: contextAccent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          contextEyebrow,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.eyebrow.copyWith(
                            color: contextAccent,
                            fontSize: 10.5,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ),
                      const Icon(
                        AppIcons.chevronRight,
                        size: 16,
                        color: CalmBluePalette.glassHeaderInkMuted,
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    contextTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(
                      color: CalmBluePalette.glassHeaderInk,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    contextSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.caption.copyWith(
                      color: CalmBluePalette.glassHeaderInkSoft,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 10,
                    runSpacing: 2,
                    children: [
                      _MetricChip(
                        color: CalmBluePalette.ringThings,
                        text: planTotal == 0
                            ? 'Plan –'
                            : '$planDone/$planTotal',
                      ),
                      _MetricChip(
                        color: CalmBluePalette.ringWater,
                        text: '${waterL}L',
                      ),
                      if (showCare && careTotal > 0)
                        _MetricChip(
                          color: CalmBluePalette.glassStatusReady,
                          text: '$careDone/$careTotal',
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({required this.color, required this.text});
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Text(
        text,
        style: AscentTextStyles.tabular(AscentTextStyles.caption).copyWith(
          color: CalmBluePalette.glassHeaderInkSoft,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _TriRingPainter extends CustomPainter {
  const _TriRingPainter({
    required this.outer,
    required this.middle,
    required this.inner,
    required this.outerColor,
    required this.middleColor,
    required this.innerColor,
    required this.trackColor,
  });

  final double outer;
  final double middle;
  final double inner;
  final Color outerColor;
  final Color middleColor;
  final Color innerColor;
  final Color trackColor;

  void _drawRing(
    Canvas canvas,
    Size size,
    double inset,
    double stroke,
    double value,
    Color color,
  ) {
    final rect = Rect.fromLTWH(
      inset,
      inset,
      size.width - inset * 2,
      size.height - inset * 2,
    );
    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    if (value <= 0.005) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      (math.pi * 2) * value.clamp(0.0, 1.0),
      false,
      paint,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 5.2;
    const gap = 2.6;
    _drawRing(canvas, size, stroke / 2, stroke, outer, outerColor);
    _drawRing(
      canvas,
      size,
      stroke / 2 + stroke + gap,
      stroke,
      middle,
      middleColor,
    );
    _drawRing(
      canvas,
      size,
      stroke / 2 + (stroke + gap) * 2,
      stroke,
      inner,
      innerColor,
    );
  }

  @override
  bool shouldRepaint(covariant _TriRingPainter old) =>
      old.outer != outer ||
      old.middle != middle ||
      old.inner != inner ||
      old.outerColor != outerColor;
}
