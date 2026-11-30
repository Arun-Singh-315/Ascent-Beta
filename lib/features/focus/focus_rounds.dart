import 'dart:math' as math;

import 'package:ascent/shared/icons/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/database/app_database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/providers/settings_provider.dart';
import '../../shared/widgets/app_chip.dart';

/// How a focus session is paced. Rounds count down, then a short guided
/// break, then the next round; Open just counts up.
enum FocusMode {
  open('Open', 0, 0, AppIcons.allInclusive),
  sprint('Sprint', 15, 3, AppIcons.bolt),
  pomodoro('Pomodoro', 25, 5, AppIcons.timer),
  deep('Deep work', 50, 10, AppIcons.psychology);

  const FocusMode(this.label, this.minutes, this.breakMinutes, this.icon);
  final String label;
  final int minutes, breakMinutes;
  final IconData icon;

  bool get rounds => minutes > 0;
  String get detail =>
      rounds ? '$minutes min · $breakMinutes min break' : 'Count up, no rounds';
}

/// Rounds in one set (the dots under the ring).
const focusRoundsPerSet = 4;

const _modeKey = 'focus_mode_v1';

class FocusModeNotifier extends Notifier<FocusMode> {
  @override
  FocusMode build() {
    final saved = ref.read(sharedPreferencesProvider).getString(_modeKey);
    return FocusMode.values.where((m) => m.name == saved).firstOrNull ??
        FocusMode.pomodoro;
  }

  void set(FocusMode m) {
    state = m;
    ref.read(sharedPreferencesProvider).setString(_modeKey, m.name);
  }
}

final focusModeProvider = NotifierProvider<FocusModeNotifier, FocusMode>(
  FocusModeNotifier.new,
);

/// Chips to pick the pace, with the chosen one's detail below.
class FocusModePicker extends ConsumerWidget {
  const FocusModePicker({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.tokens;
    final mode = ref.watch(focusModeProvider);
    return Column(
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in FocusMode.values)
              AppChip(
                key: ValueKey('focus_mode_${m.name}'),
                label: m.label,
                icon: m.icon,
                isSelected: m == mode,
                onTap: () {
                  HapticFeedback.selectionClick();
                  ref.read(focusModeProvider.notifier).set(m);
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          mode.detail,
          key: const ValueKey('focus_mode_detail'),
          style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
        ),
      ],
    );
  }
}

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
    const stroke = 10.0;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - stroke;
    if (glow > 0) {
      canvas.drawCircle(
        c,
        r + stroke * .5 + 6 * glow,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: .10 + .12 * glow),
              color.withValues(alpha: 0),
            ],
            stops: const [.80, .92, 1],
          ).createShader(Rect.fromCircle(center: c, radius: r + 24)),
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
        ..color = track,
    );
    if (progress <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter o) =>
      o.progress != progress || o.glow != glow || o.color != color;
}

/// Dots for the rounds of a set: done, current (wide), to go.
class FocusRoundDots extends StatelessWidget {
  const FocusRoundDots({super.key, required this.round});

  /// 1-based round within the set.
  final int round;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final inSet = ((round - 1) % focusRoundsPerSet) + 1;
    return Semantics(
      label: 'Round $round',
      child: Row(
        key: const ValueKey('focus_round_dots'),
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= focusRoundsPerSet; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == inSet ? 18 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: i <= inSet ? t.action : t.separator,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
        ],
      ),
    );
  }
}

/// A guided breather between rounds: a circle grows as you breathe in
/// (4 s) and shrinks as you breathe out (4 s), with the time left.
class BreathingBreak extends StatefulWidget {
  const BreathingBreak({super.key, required this.secondsLeft});
  final int secondsLeft;

  @override
  State<BreathingBreak> createState() => _BreathingBreakState();
}

class _BreathingBreakState extends State<BreathingBreak>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = .5;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final m = widget.secondsLeft ~/ 60, s = widget.secondsLeft % 60;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final v = _c.value;
        final inhale = v < .5;
        final scale = inhale
            ? Curves.easeInOut.transform(v * 2)
            : 1 - Curves.easeInOut.transform((v - .5) * 2);
        return Column(
          key: const ValueKey('focus_break'),
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 150,
              child: Center(
                child: Container(
                  width: 70 + 80 * scale,
                  height: 70 + 80 * scale,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: t.success.withValues(alpha: .10 + .10 * scale),
                    border: Border.all(
                      color: t.success.withValues(alpha: .5),
                      width: 2,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              MediaQuery.disableAnimationsOf(context)
                  ? 'Breathe slowly'
                  : inhale
                  ? 'Breathe in'
                  : 'Breathe out',
              style: AscentTextStyles.homeTitle.copyWith(color: t.label),
            ),
            const SizedBox(height: 4),
            Text(
              'Break · $m:${s.toString().padLeft(2, '0')} left',
              style: AscentTextStyles.meta.copyWith(
                color: t.labelSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        );
      },
    );
  }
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
    final today = DateTime.now();
    return Material(
      color: t.surface,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: t.separator),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('focus_week'),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'This week · ${_fmt(total)}',
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                  ),
                  if (streak > 1)
                    Text(
                      '$streak-day streak',
                      style: AscentTextStyles.meta.copyWith(color: t.warning),
                    ),
                  Icon(AppIcons.chevronRight, color: t.labelTertiary),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 64,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Flexible(
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(end: week[i] / most),
                                  duration: Duration(
                                    milliseconds:
                                        MediaQuery.disableAnimationsOf(context)
                                        ? 0
                                        : 500 + 40 * i,
                                  ),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, v, _) =>
                                      FractionallySizedBox(
                                        heightFactor: math.max(v, .06),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: i == 6
                                                ? t.action
                                                : t.action.withValues(
                                                    alpha: .3,
                                                  ),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                        ),
                                      ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                DateFormat(
                                  'EEEEE',
                                ).format(today.subtract(Duration(days: 6 - i))),
                                style: AscentTextStyles.caption.copyWith(
                                  color: i == 6 ? t.action : t.labelTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
