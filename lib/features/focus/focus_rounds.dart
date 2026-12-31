import 'dart:math' as math;

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';

/// The timer ring. While running, a soft glow breathes around it (8 s);
/// it is still under reduce-motion and while paused.
class FocusRing extends StatefulWidget {
  const FocusRing({
    super.key,
    required this.progress,
    required this.color,
    required this.breathing,
    required this.child,
    this.size = 240,
  });
  final double progress;
  final Color color;
  final bool breathing;
  final Widget child;
  final double size;

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  void _sync() {
    final move = widget.breathing && !MediaQuery.disableAnimationsOf(context);
    if (move && !_c.isAnimating) {
      _c.repeat();
    } else if (!move && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(FocusRing old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return SizedBox.square(
      dimension: widget.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) {
                final breath = widget.breathing
                    ? (1 - math.cos(_c.value * 2 * math.pi)) / 2
                    : 0.0;
                return TweenAnimationBuilder<double>(
                  tween: Tween(end: widget.progress),
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOutCubic,
                  builder: (context, p, _) => CustomPaint(
                    size: Size.square(widget.size),
                    painter: _RingPainter(
                      progress: p,
                      color: widget.color,
                      track: t.separator,
                      glow: breath,
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 34),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.progress,
    required this.color,
    required this.track,
    required this.glow,
  });
  final double progress, glow;
  final Color color, track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 9.0;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - stroke - 8;

    // Precision chronograph 60-tick bezel around the outer dial.
    const tickCount = 60;
    final majorPaint = Paint()
      ..color = track.withValues(alpha: 0.95)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final minorPaint = Paint()
      ..color = track.withValues(alpha: 0.45)
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    final activeTickPaint = Paint()
      ..color = color.withValues(alpha: 0.72)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final outerR = r + stroke + 5;
    for (var i = 0; i < tickCount; i++) {
      final isMajor = i % 5 == 0;
      final frac = i / tickCount;
      final angle = -math.pi / 2 + frac * 2 * math.pi;
      final len = isMajor ? 6.0 : 3.0;
      final p1 = Offset(
        c.dx + (outerR - len) * math.cos(angle),
        c.dy + (outerR - len) * math.sin(angle),
      );
      final p2 = Offset(
        c.dx + outerR * math.cos(angle),
        c.dy + outerR * math.sin(angle),
      );
      final lit = progress > 0 && frac <= progress.clamp(0.0, 1.0);
      canvas.drawLine(
        p1,
        p2,
        lit ? activeTickPaint : (isMajor ? majorPaint : minorPaint),
      );
    }

    if (glow > 0) {
      canvas.drawCircle(
        c,
        r + stroke * .5 + 6 * glow,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: .09 + .11 * glow),
              color.withValues(alpha: 0),
            ],
            stops: const [.78, .92, 1],
          ).createShader(Rect.fromCircle(center: c, radius: r + 26)),
      );
    }
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = track.withValues(alpha: 0.65),
    );
    final clamped = progress.clamp(0.0, 1.0);
    if (clamped <= 0) return;
    final sweep = 2 * math.pi * clamped;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );

    // Crisp leading bezel dot gliding along the progress arc tip.
    final tipAngle = -math.pi / 2 + sweep;
    final tip = Offset(
      c.dx + r * math.cos(tipAngle),
      c.dy + r * math.sin(tipAngle),
    );
    canvas.drawCircle(tip, stroke * 0.55, Paint()..color = color);
    canvas.drawCircle(
      tip,
      stroke * 0.25,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(_RingPainter o) =>
      o.progress != progress || o.glow != glow || o.color != color;
}

/// Focus minutes for the last 7 days, oldest first (today last).
final focusWeekProvider = StreamProvider.autoDispose<List<int>>((ref) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final start = today.subtract(const Duration(days: 6));
  return ref
      .watch(timeSessionDaoProvider)
      .watchSessionsBetween(start, today.add(const Duration(days: 1)))
      .map((sessions) {
        final minutes = List<int>.filled(7, 0);
        for (final TimeSession s in sessions) {
          final d = DateTime(
            s.startedAt.year,
            s.startedAt.month,
            s.startedAt.day,
          );
          final i = d.difference(start).inDays;
          if (i < 0 || i > 6) continue;
          final secs = TimeSessionDao.computeActiveDurationSeconds(
            s.startedAt,
            s.endedAt ?? (s.status == 'running' ? DateTime.now() : s.startedAt),
            s.pausedIntervals,
          );
          minutes[i] += secs ~/ 60;
        }
        return minutes;
      });
});

/// A small week chart: one bar per day, today highlighted, with the
/// total. Tapping opens the full Focus history.
class FocusWeekCard extends ConsumerWidget {
  const FocusWeekCard({super.key, required this.onOpen});
  final VoidCallback onOpen;

  static String _fmt(int minutes) => minutes >= 60
      ? '${minutes ~/ 60}h ${minutes % 60}m'
      : minutes == 0
      ? '–'
      : '${minutes}m';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final week = ref.watch(focusWeekProvider).value ?? List<int>.filled(7, 0);
    final total = week.fold<int>(0, (a, b) => a + b);
    final most = week.fold<int>(1, math.max);
    final streak = () {
      var n = 0;
      for (var i = 6; i >= 0; i--) {
        if (week[i] > 0) {
          n++;
        } else if (i != 6) {
          break;
        }
      }
      return n;
    }();
    return Material(
      color: t.surface,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: t.separator),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('focus_week'),
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(
              children: [
                // A tiny week: one bar per day, today in full colour.
                SizedBox(
                  height: 26,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < 7; i++)
                        TweenAnimationBuilder<double>(
                          tween: Tween(end: week[i] / most),
                          duration: Duration(
                            milliseconds:
                                MediaQuery.disableAnimationsOf(context)
                                ? 0
                                : 400 + 40 * i,
                          ),
                          curve: Curves.easeOutCubic,
                          builder: (context, v, _) => Container(
                            width: 6,
                            height: 4 + 22 * v,
                            margin: const EdgeInsets.only(right: 3),
                            decoration: BoxDecoration(
                              color: i == 6
                                  ? t.action
                                  : t.action.withValues(alpha: .3),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'This week · ${_fmt(total)}'
                    '${streak > 1 ? ' · $streak-day streak' : ''}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.label.copyWith(color: t.label),
                  ),
                ),
                Icon(AppIcons.chevronRight, color: t.labelTertiary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
