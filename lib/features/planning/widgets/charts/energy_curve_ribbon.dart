import 'package:flutter/material.dart';

import '../../../../app/theme/ascent_tokens.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/energy_curve.dart';
import '../../../../core/planning/planner_models.dart';

/// Compact smooth Circadian Energy Curve graph showing the user's chosen peak
/// focus rhythm (`Morning` / `Steady` / `Evening`) across their waking day.
class EnergyCurveRibbon extends StatelessWidget {
  const EnergyCurveRibbon({
    super.key,
    required this.peak,
    required this.wakeMinute,
    required this.sleepMinute,
    this.height = 54,
  });

  final EnergyPeak peak;
  final int wakeMinute;
  final int sleepMinute;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final samples = sampleEnergyCurve(
      peak: peak,
      wakeMinute: wakeMinute,
      sleepMinute: sleepMinute,
      points: 20,
    );
    final window = peakEnergyWindow(
      peak: peak,
      wakeMinute: wakeMinute,
      sleepMinute: sleepMinute,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'ENERGY · ${peak.label.toUpperCase()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.eyebrow.copyWith(
                  color: t.labelTertiary,
                ),
              ),
            ),
            Text(
              'Peak ${window.label}',
              style: AscentTextStyles.tabular(
                AscentTextStyles.caption,
              ).copyWith(color: t.action, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: height,
          child: CustomPaint(
            painter: _CurvePainter(
              samples: samples,
              lineColor: t.action,
              fillColor: t.action.withValues(alpha: 0.12),
              baselineColor: t.separator,
            ),
          ),
        ),
      ],
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.samples,
    required this.lineColor,
    required this.fillColor,
    required this.baselineColor,
  });

  final List<double> samples;
  final Color lineColor;
  final Color fillColor;
  final Color baselineColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.length < 2) return;
    final h = size.height;
    final w = size.width;
    canvas.drawLine(
      Offset(0, h - 1),
      Offset(w, h - 1),
      Paint()
        ..color = baselineColor
        ..strokeWidth = 1,
    );

    final pts = <Offset>[
      for (var i = 0; i < samples.length; i++)
        Offset(
          w * i / (samples.length - 1),
          h - 6 - (h - 14) * samples[i].clamp(0.1, 1.0),
        ),
    ];

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final p0 = pts[i];
      final p1 = pts[i + 1];
      final cx = (p0.dx + p1.dx) / 2;
      path.cubicTo(cx, p0.dy, cx, p1.dy, p1.dx, p1.dy);
    }

    final fill = Path.from(path)
      ..lineTo(w, h - 1)
      ..lineTo(0, h - 1)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [fillColor, fillColor.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.lineColor != lineColor || old.samples != samples;
}
