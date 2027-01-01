import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme/ascent_tokens.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/day_balance.dart';
import '../../../../core/planning/planner_models.dart';

/// Crisp rounded-cap multi-segment Donut Ring summarizing where the user's day
/// is going (Focus · Meals · Care · Tasks · Free) plus a calm coaching insight.
class TimeMixRing extends StatelessWidget {
  const TimeMixRing({
    super.key,
    required this.balance,
    this.size = 96,
    this.expanded = true,
  });

  final DayBalanceSummary balance;
  final double size;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final segments = <(String, int, Color)>[
      ('Focus', balance.focusMinutes, t.action),
      ('Meals', balance.mealMinutes, t.success),
      if (balance.careMinutes > 0) ('Care', balance.careMinutes, t.care),
      ('Tasks', balance.errandMinutes, t.warning),
      ('Free', balance.freeMinutes, t.recessed),
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: Size.square(size),
                painter: _RingPainter(
                  segments: [for (final s in segments) (s.$2.toDouble(), s.$3)],
                  trackColor: t.recessed,
                ),
              ),
              Padding(
                padding: EdgeInsets.all(size * 0.21),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        formatDurationCompact(balance.bookedMinutes),
                        style: AscentTextStyles.tabular(AscentTextStyles.label)
                            .copyWith(
                              color: t.label,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      Text(
                        'booked',
                        style: AscentTextStyles.caption.copyWith(
                          color: t.labelTertiary,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (expanded)
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    for (final s in segments)
                      if (s.$1 != 'Free' || balance.bookedMinutes == 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: s.$3,
                                borderRadius: BorderRadius.circular(2.5),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                '${s.$1} ${formatDurationCompact(s.$2)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    AscentTextStyles.tabular(
                                      AscentTextStyles.caption,
                                    ).copyWith(
                                      color: t.labelSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                              ),
                            ),
                          ],
                        ),
                  ],
                ),
              if (expanded) const SizedBox(height: 8),
              Text(
                balance.coachingLine,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(
                  color: t.labelSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.segments, required this.trackColor});
  final List<(double, Color)> segments;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = (size.width * 0.11).clamp(7.0, 12.0);
    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final total = segments.fold<double>(0, (s, e) => s + e.$1);
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, trackPaint);
    if (total <= 0) return;

    var start = -math.pi / 2;
    const gap = 0.06;
    for (final (val, color) in segments) {
      if (val <= 0) continue;
      final sweep = (val / total) * (math.pi * 2);
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      final drawSweep = sweep > gap * 1.4 ? sweep - gap : sweep;
      canvas.drawArc(rect, start + gap / 2, drawSweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.trackColor != trackColor || old.segments != segments;
}
