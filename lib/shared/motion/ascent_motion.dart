import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../widgets/ascent_press_feedback.dart';

/// Shared modern motion & surface primitives for Ascent.
///
/// Designed for calm, professional, physics-driven polish (never noisy or
/// neon). Every animation honors `MediaQuery.disableAnimationsOf(context)` and
/// `TickerMode` so off-screen views do zero work and reduce-motion is respected.

/// Calm breathing status dot for genuinely live states (active trip, running
/// timer, live sync). Only allocates a repeating ticker when [active] is true.
class AscentLivePulse extends StatefulWidget {
  const AscentLivePulse({
    super.key,
    required this.color,
    this.size = 8,
    this.active = true,
  });

  final Color color;
  final double size;
  final bool active;

  @override
  State<AscentLivePulse> createState() => _AscentLivePulseState();
}

class _AscentLivePulseState extends State<AscentLivePulse>
    with SingleTickerProviderStateMixin {
  AnimationController? _ctrl;

  void _syncTicker() {
    final animate =
        widget.active &&
        mounted &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (animate) {
      final c = _ctrl ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1800),
      );
      if (!c.isAnimating) c.repeat();
    } else {
      _ctrl?.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant AscentLivePulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _syncTicker();
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final core = Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    );
    final ctrl = _ctrl;
    if (!widget.active ||
        ctrl == null ||
        MediaQuery.disableAnimationsOf(context)) {
      return SizedBox(
        width: widget.size * 2,
        height: widget.size * 2,
        child: Center(child: core),
      );
    }
    return SizedBox(
      width: widget.size * 2,
      height: widget.size * 2,
      child: AnimatedBuilder(
        animation: ctrl,
        builder: (_, child) {
          final t = Curves.easeOut.transform(ctrl.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: 1.0 + t * 1.15,
                child: Container(
                  width: widget.size,
                  height: widget.size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: (1 - t) * 0.42),
                  ),
                ),
              ),
              child!,
            ],
          );
        },
        child: core,
      ),
    );
  }
}

/// Finite, staggered fade + subtle upward rise (caps stagger at index 6 so
/// long lists stay instantaneous). Settles cleanly under `pumpAndSettle`.
class AscentEntrance extends StatelessWidget {
  const AscentEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.offsetY = 10,
    this.duration = const Duration(milliseconds: 300),
  });

  final Widget child;
  final int index;
  final double offsetY;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final capped = index.clamp(0, 6);
    final totalMs = duration.inMilliseconds + capped * 36;
    final delayFraction = (capped * 36) / totalMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: totalMs),
      curve: Interval(delayFraction, 1.0, curve: Curves.easeOutCubic),
      child: child,
      builder: (_, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(
          offset: Offset(0, (1 - v) * offsetY),
          child: child,
        ),
      ),
    );
  }
}

/// Smoothly animates tabular integers (e.g. countdown days, trip counts, spend)
/// whenever [value] changes or mounts. Finite animation — safe for tests.
class AscentRollingNumber extends StatelessWidget {
  const AscentRollingNumber({
    super.key,
    required this.value,
    this.prefix = '',
    this.suffix = '',
    this.style,
    this.duration = const Duration(milliseconds: 420),
    this.maxLines = 1,
  });

  final num value;
  final String prefix;
  final String suffix;
  final TextStyle? style;
  final Duration duration;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = AscentTextStyles.tabular(
      style ?? AscentTextStyles.value.copyWith(color: context.tokens.label),
    );
    final target = value.toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(
        '$prefix${target.round()}$suffix',
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: effectiveStyle,
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text(
        '$prefix${v.round()}$suffix',
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: effectiveStyle,
      ),
    );
  }
}

/// Modern tonal surface card — uses layered ambient elevation in light mode
/// and crisp graphite depth in dark mode (minimizing wireframe box clutter).
class AscentTonalCard extends StatelessWidget {
  const AscentTonalCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 20,
    this.onTap,
    this.color,
    this.borderColor,
    this.elevated = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final r = BorderRadius.circular(radius);
    final bg = color ?? t.surface;
    final edge = borderColor;

    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: r,
        border: edge != null
            ? Border.all(color: edge, width: 1)
            : Border.all(
                color: t.separator.withValues(alpha: isDark ? 0.85 : 0.45),
                width: 0.75,
              ),
        boxShadow: isDark || !elevated
            ? null
            : [
                BoxShadow(
                  color: t.label.withValues(alpha: 0.035),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: t.label.withValues(alpha: 0.02),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: r,
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : InkWell(
                onTap: onTap,
                borderRadius: r,
                splashColor: t.action.withValues(alpha: 0.06),
                highlightColor: t.action.withValues(alpha: 0.03),
                child: Padding(padding: padding, child: child),
              ),
      ),
    );

    if (onTap == null) return card;
    return AscentPressFeedback(child: card);
  }
}
