import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/services/haptics.dart';
import '../../shared/icons/app_icons.dart';
import '../../shared/widgets/ascent_button.dart';
import 'hydration_pace.dart';

/// Today's water as a line from morning to night: each drink steps it up,
/// a dashed line shows a steady pace to the goal, the goal is a level and
/// now is marked. Drag along it to read any hour.
class WaterDayChart extends StatefulWidget {
  const WaterDayChart({
    super.key,
    required this.drinks,
    required this.goalMl,
    required this.now,
  });
  final List<(DateTime, int)> drinks;
  final int goalMl;
  final DateTime now;

  static const from = 7.0, to = 23.0;

  @override
  State<WaterDayChart> createState() => _WaterDayChartState();
}

class _WaterDayChartState extends State<WaterDayChart> {
  double? _at;

  void _read(Offset p, double width) {
    const span = WaterDayChart.to - WaterDayChart.from;
    final h = (WaterDayChart.from + (p.dx / width).clamp(0.0, 1.0) * span);
    final snapped = (h * 2).round() / 2;
    if (snapped != _at) {
      AscentHaptics.selectionClick();
      setState(() => _at = snapped);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final steps = waterSteps(widget.drinks);
    String? read;
    if (_at case final h?) {
      final at = DateTime(2000, 1, 1, h.floor(), ((h % 1) * 60).round());
      final drank = steps.lastWhere((s) => s.$1 <= h, orElse: () => (0, 0)).$2;
      read = [
        DateFormat('h:mm a').format(at).toLowerCase(),
        drank == 0 ? 'nothing yet' : '${waterAmount(drank)} so far',
        'steady pace ${waterAmount(steadyPaceMl(at, widget.goalMl))}',
      ].join(' · ');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 20,
          child: Text(
            read ?? 'Your day · drag to see any hour',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.tabular(AscentTextStyles.meta).copyWith(
              color: read == null ? t.labelTertiary : t.label,
              fontWeight: read == null ? null : FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, box) => GestureDetector(
            key: const ValueKey('water_day_chart'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) => _read(d.localPosition, box.maxWidth),
            onHorizontalDragUpdate: (d) => _read(d.localPosition, box.maxWidth),
            onHorizontalDragEnd: (_) => setState(() => _at = null),
            child: Semantics(
              label:
                  'Water today: ${waterAmount(steps.isEmpty ? 0 : steps.last.$2)} '
                  'of ${waterAmount(widget.goalMl)}',
              child: CustomPaint(
                size: Size(box.maxWidth, 96),
                painter: _DayLine(
                  steps: steps,
                  goal: widget.goalMl,
                  now: widget.now.hour + widget.now.minute / 60,
                  at: _at,
                  line: t.water,
                  ghost: t.labelTertiary,
                  grid: t.separator,
                  good: t.success,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final (label, align) in [
              ('7 am', TextAlign.left),
              ('3 pm', TextAlign.center),
              ('11 pm', TextAlign.right),
            ])
              Expanded(
                child: Text(
                  label,
                  textAlign: align,
                  style: AscentTextStyles.meta.copyWith(color: t.labelTertiary),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _DayLine extends CustomPainter {
  _DayLine({
    required this.steps,
    required this.goal,
    required this.now,
    required this.at,
    required this.line,
    required this.ghost,
    required this.grid,
    required this.good,
  });
  final List<(double, int)> steps;
  final int goal;
  final double now;
  final double? at;
  final Color line, ghost, grid, good;

  @override
  void paint(Canvas canvas, Size size) {
    const from = WaterDayChart.from, to = WaterDayChart.to, pad = 6.0;
    final h = size.height - pad * 2;
    final top = math.max(goal, steps.isEmpty ? 0 : steps.last.$2) * 1.1;
    double x(double hour) =>
        size.width * ((hour.clamp(from, to) - from) / (to - from));
    double y(num ml) => pad + h - h * (ml / (top <= 0 ? 1 : top));

    final guide = Paint()
      ..color = grid
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, pad + h), Offset(size.width, pad + h), guide);

    // The goal, dotted.
    final gy = y(goal);
    final dot = Paint()
      ..color = good.withValues(alpha: .7)
      ..strokeWidth = 1.2;
    for (var dx = 0.0; dx < size.width; dx += 6) {
      canvas.drawLine(Offset(dx, gy), Offset(dx + 2.5, gy), dot);
    }

    // A steady pace, dashed: nothing at 8, the goal by 22.
    final pace = Paint()
      ..color = ghost.withValues(alpha: .8)
      ..strokeWidth = 1.3;
    final a = Offset(x(8), y(0)), b = Offset(x(22), y(goal));
    final len = (b - a).distance;
    final dir = (b - a) / len;
    for (var d = 0.0; d < len; d += 8) {
      canvas.drawLine(a + dir * d, a + dir * math.min(d + 4, len), pace);
    }
    canvas.drawLine(b, Offset(size.width, b.dy), pace);

    // What you drank: a step up at each drink, flat until now.
    final end = math
        .max(now, steps.isEmpty ? from : steps.last.$1)
        .clamp(from, to);
    final path = Path()..moveTo(x(from), y(0));
    var level = 0;
    for (final (hour, total) in steps) {
      path
        ..lineTo(x(hour), y(level))
        ..lineTo(x(hour), y(total));
      level = total;
    }
    path.lineTo(x(end), y(level));
    final fill = Path.from(path)
      ..lineTo(x(end), pad + h)
      ..lineTo(x(from), pad + h)
      ..close();
    canvas.drawPath(fill, Paint()..color = line.withValues(alpha: .12));
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    final nowAt = Offset(x(end), y(level));
    canvas.drawCircle(nowAt, 7, Paint()..color = line.withValues(alpha: .18));
    canvas.drawCircle(nowAt, 3.5, Paint()..color = line);

    if (at != null) {
      final ax = x(at!);
      canvas.drawLine(
        Offset(ax, 0),
        Offset(ax, size.height),
        Paint()
          ..color = ghost
          ..strokeWidth = 1,
      );
    }
  }

  @override
  bool shouldRepaint(_DayLine o) =>
      o.at != at ||
      o.now != now ||
      o.goal != goal ||
      o.line != line ||
      o.steps.length != steps.length ||
      (steps.isNotEmpty && o.steps.last != steps.last);
}

/// The last seven days as bars against the goal line, today outlined,
/// days on goal in green, with the week's numbers under them.
class WaterWeek extends StatelessWidget {
  const WaterWeek({super.key, required this.history, required this.goalMl});
  final List<DailyHydrationRecord> history;
  final int goalMl;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    if (history.isEmpty) return const SizedBox.shrink();
    final days = [...history]..sort((a, b) => a.date.compareTo(b.date));
    final total = days.fold<int>(0, (s, r) => s + r.totalMl);
    final logged = days.where((r) => r.totalMl > 0).length;
    final avg = logged == 0 ? 0 : (total / logged).round();
    final met = days.where((r) => r.isGoalMet).length;
    final top =
        [
          goalMl,
          for (final d in days) d.totalMl,
        ].fold<int>(1, math.max).toDouble() *
        1.1;
    Widget stat(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.tabular(
              AscentTextStyles.value,
            ).copyWith(color: t.label),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
        ],
      ),
    );
    return Column(
      key: const ValueKey('water_week'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 92,
          child: Stack(
            children: [
              // The goal line.
              Positioned(
                left: 0,
                right: 0,
                bottom: 92 * (goalMl / top),
                child: Container(
                  height: 1,
                  color: t.success.withValues(alpha: .5),
                ),
              ),
              Positioned.fill(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (i, d) in days.indexed)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: Tooltip(
                            message:
                                '${DateFormat('EEE d').format(d.date)}: '
                                '${waterAmount(d.totalMl)}',
                            child: Container(
                              height: math.max(4, 92 * (d.totalMl / top)),
                              decoration: BoxDecoration(
                                color: d.totalMl == 0
                                    ? t.recessed
                                    : d.isGoalMet
                                    ? t.success.withValues(alpha: .75)
                                    : t.water.withValues(alpha: .55),
                                borderRadius: BorderRadius.circular(6),
                                border: i == days.length - 1
                                    ? Border.all(color: t.water, width: 1)
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final (i, d) in days.indexed)
              Expanded(
                child: Text(
                  DateFormat('E').format(d.date).substring(0, 1),
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.meta.copyWith(
                    color: i == days.length - 1 ? t.label : t.labelTertiary,
                    fontWeight: i == days.length - 1 ? FontWeight.w600 : null,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            stat(waterAmount(total), 'This week'),
            stat(waterAmount(avg), 'A day logged'),
            stat('$met of ${days.length}', 'Days on goal'),
          ],
        ),
      ],
    );
  }
}

/// Today at a glance: how much (big, in litres), a ring, how it's going
/// against a steady pace, the day as a line, and the last drink with Undo.
class WaterToday extends StatelessWidget {
  const WaterToday({
    super.key,
    required this.drinks,
    required this.goalMl,
    required this.now,
    required this.onUndo,
  });
  final List<(DateTime, int)> drinks;
  final int goalMl;
  final DateTime now;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final drank = drinks.fold<int>(0, (s, d) => s + d.$2);
    final met = goalMl > 0 && drank >= goalMl;
    final share = goalMl <= 0 ? 0.0 : (drank / goalMl).clamp(0.0, 1.0);
    final status = drank == 0
        ? 'Record your first sip below'
        : waterStatus(now, drank, goalMl);
    final behind = status.endsWith('behind');
    final tint = met || status.startsWith('Ahead') || status == 'On track'
        ? t.success
        : behind
        ? t.warning
        : t.water;
    final last = drinks.isEmpty
        ? null
        : drinks.reduce((a, b) => a.$1.isAfter(b.$1) ? a : b);
    final ring = SizedBox.square(
      dimension: 84,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: share),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
        builder: (_, v, _) => CustomPaint(
          painter: _Ring(
            value: v,
            track: t.recessed,
            fill: met ? t.success : t.water,
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  drank == 0 ? 'First sip' : '${(share * 100).round()}%',
                  style: AscentTextStyles.tabular(
                    AscentTextStyles.label,
                  ).copyWith(color: t.label),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final numbers = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Today so far',
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: drank == 0 ? '0 L' : waterAmount(drank),
                  style: AscentTextStyles.tabular(
                    AscentTextStyles.bigNumber,
                  ).copyWith(color: t.label),
                ),
                TextSpan(
                  text: '  of ${waterAmount(goalMl)}',
                  style: AscentTextStyles.row.copyWith(color: t.labelSecondary),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          key: const ValueKey('water_status'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: tint.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            met ? 'Goal reached' : status,
            style: AscentTextStyles.meta.copyWith(
              color: tint,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) =>
              box.maxWidth < 260 ||
                  MediaQuery.textScalerOf(context).scale(1) > 1.5
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [ring, const SizedBox(height: 12), numbers],
                )
              : Row(
                  children: [
                    ring,
                    const SizedBox(width: 16),
                    Expanded(child: numbers),
                  ],
                ),
        ),
        if (goalMl > 0) ...[
          const SizedBox(height: 16),
          WaterDayChart(drinks: drinks, goalMl: goalMl, now: now),
        ],
        if (last != null) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${drinks.length} ${drinks.length == 1 ? 'drink' : 'drinks'}'
                  ' · last ${DateFormat('h:mm a').format(last.$1).toLowerCase()}',
                  style: AscentTextStyles.meta.copyWith(
                    color: t.labelSecondary,
                  ),
                ),
              ),
              AscentButton.ghost(
                key: const ValueKey('water_undo_last'),
                compact: true,
                icon: AppIcons.undo,
                label: 'Undo ${last.$2} ml',
                onPressed: onUndo,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Ring extends CustomPainter {
  _Ring({required this.value, required this.track, required this.fill});
  final double value;
  final Color track, fill;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2 - 5;
    final c = size.center(Offset.zero);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(c, r, p..color = track);
    if (value > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r),
        -math.pi / 2,
        2 * math.pi * value,
        false,
        p..color = fill,
      );
    }
  }

  @override
  bool shouldRepaint(_Ring o) =>
      o.value != value || o.fill != fill || o.track != track;
}
