import 'package:flutter/material.dart';

import '../../../../app/theme/ascent_tokens.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/energy_curve.dart';
import '../../../../core/planning/planner_models.dart';

/// Smooth Circadian Energy Curve graph with real waking-hour axis labels and
/// an optional live **Now** indicator dot showing where your energy sits right now.
class EnergyCurveRibbon extends StatelessWidget {
  const EnergyCurveRibbon({
    super.key,
    required this.peak,
    required this.wakeMinute,
    required this.sleepMinute,
    this.nowMinute,
    this.height = 54,
  });

  final EnergyPeak peak;
  final int wakeMinute;
  final int sleepMinute;
  final int? nowMinute;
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
    final midMinute = wakeMinute + (sleepMinute - wakeMinute) ~/ 2;
    final showNow =
        nowMinute != null &&
        nowMinute! >= wakeMinute &&
        nowMinute! <= sleepMinute;
    final nowFrac = showNow
        ? ((nowMinute! - wakeMinute) / (sleepMinute - wakeMinute)).clamp(
            0.0,
            1.0,
          )
        : null;
    final nowScore = showNow
        ? energyScoreAt(
            minuteOfDay: nowMinute!,
            peak: peak,
            wakeMinute: wakeMinute,
            sleepMinute: sleepMinute,
          )
        : null;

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
            Flexible(
              child: Text(
                'Peak ${window.label}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.tabular(
                  AscentTextStyles.caption,
                ).copyWith(color: t.action, fontWeight: FontWeight.w600),
              ),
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
              nowFrac: nowFrac,
              nowScore: nowScore,
              dotStrokeColor: t.surface,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(
              formatMinuteOfDay(wakeMinute),
              style: AscentTextStyles.tabular(
                AscentTextStyles.caption,
              ).copyWith(color: t.labelTertiary, fontSize: 10),
            ),
            const Spacer(),
            Text(
              formatMinuteOfDay(midMinute),
              style: AscentTextStyles.tabular(
                AscentTextStyles.caption,
              ).copyWith(color: t.labelTertiary, fontSize: 10),
            ),
            const Spacer(),
            Text(
              formatMinuteOfDay(sleepMinute),
              style: AscentTextStyles.tabular(
                AscentTextStyles.caption,
              ).copyWith(color: t.labelTertiary, fontSize: 10),
            ),
          ],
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
    this.nowFrac,
    this.nowScore,
    required this.dotStrokeColor,
  });

  final List<double> samples;
  final Color lineColor;
  final Color fillColor;
  final Color baselineColor;
  final double? nowFrac;
  final double? nowScore;
  final Color dotStrokeColor;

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

    if (nowFrac != null && nowScore != null) {
      final nx = w * nowFrac!;
      final ny = h - 6 - (h - 14) * nowScore!.clamp(0.1, 1.0);
      canvas.drawLine(
        Offset(nx, ny),
        Offset(nx, h - 1),
        Paint()
          ..color = lineColor.withValues(alpha: 0.35)
          ..strokeWidth = 1.2,
      );
      canvas.drawCircle(Offset(nx, ny), 5.5, Paint()..color = dotStrokeColor);
      canvas.drawCircle(Offset(nx, ny), 3.6, Paint()..color = lineColor);
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.lineColor != lineColor ||
      old.samples != samples ||
      old.nowFrac != nowFrac;
}
