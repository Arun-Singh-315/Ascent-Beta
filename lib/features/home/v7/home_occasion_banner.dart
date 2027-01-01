import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/calendar/special_occasion.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';

/// Tasteful, calendar-based festive decoration banner inside the dark glass
/// Home header. Uses only [CalmBluePalette] tokens, respects reduce-motion,
/// and never overflows at `320 px @ 2.0×`.
class HomeOccasionBanner extends StatefulWidget {
  const HomeOccasionBanner({
    super.key,
    required this.occasion,
    required this.onAction,
    required this.onDismiss,
  });

  final SpecialOccasion occasion;
  final VoidCallback onAction;
  final VoidCallback onDismiss;

  @override
  State<HomeOccasionBanner> createState() => _HomeOccasionBannerState();
}

class _HomeOccasionBannerState extends State<HomeOccasionBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _shimmer.stop();
    } else if (!_shimmer.isAnimating) {
      _shimmer.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  (Color accent, Color secondary, IconData icon) _paletteFor(
    OccasionTheme theme,
  ) => switch (theme) {
    OccasionTheme.newYear => (
      CalmBluePalette.occasionGold,
      CalmBluePalette.occasionSky,
      AppIcons.star,
    ),
    OccasionTheme.birthday => (
      CalmBluePalette.occasionRose,
      CalmBluePalette.occasionGold,
      AppIcons.sparkleFill,
    ),
    OccasionTheme.diwali => (
      CalmBluePalette.occasionGold,
      CalmBluePalette.occasionSaffron,
      AppIcons.wbSunny,
    ),
    OccasionTheme.holi => (
      CalmBluePalette.occasionRose,
      CalmBluePalette.occasionSky,
      AppIcons.spa,
    ),
    OccasionTheme.christmas => (
      CalmBluePalette.occasionMint,
      CalmBluePalette.occasionCrimson,
      AppIcons.star,
    ),
    OccasionTheme.patriotic => (
      CalmBluePalette.occasionSaffron,
      CalmBluePalette.occasionMint,
      AppIcons.flag,
    ),
    OccasionTheme.festive => (
      CalmBluePalette.occasionSaffron,
      CalmBluePalette.occasionGold,
      AppIcons.sparkleFill,
    ),
    OccasionTheme.freshMonth => (
      CalmBluePalette.occasionSky,
      CalmBluePalette.occasionMint,
      AppIcons.calendarToday,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (accent, secondary, icon) = _paletteFor(widget.occasion.theme);
    return ClipRRect(
      key: ValueKey('home_occasion_${widget.occasion.id}'),
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _shimmer,
              builder: (_, _) => DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      accent.withValues(alpha: 0.16),
                      secondary.withValues(alpha: 0.08),
                      CalmBluePalette.glassHeaderPanelFill,
                    ],
                  ),
                ),
                child: CustomPaint(
                  painter: _OccasionMotifPainter(
                    accent: accent,
                    secondary: secondary,
                    theme: widget.occasion.theme,
                    phase: _shimmer.value,
                  ),
                ),
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(13, 11, 10, 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: accent.withValues(alpha: 0.34)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: 11, color: accent),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                widget.occasion.eyebrow,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.eyebrow.copyWith(
                                  color: accent,
                                  fontSize: 9.8,
                                  letterSpacing: 0.65,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      key: const ValueKey('home_occasion_dismiss'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        AscentHaptics.selectionClick();
                        widget.onDismiss();
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          AppIcons.close,
                          size: 14,
                          color: CalmBluePalette.glassHeaderInkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  widget.occasion.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.section.copyWith(
                    color: CalmBluePalette.glassHeaderInk,
                    fontSize: 17.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.occasion.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: CalmBluePalette.glassHeaderInkSoft,
                    fontSize: 12.2,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 9),
                InkWell(
                  key: const ValueKey('home_occasion_action'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    AscentHaptics.lightImpact();
                    widget.onAction();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: accent.withValues(alpha: 0.48)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            widget.occasion.actionLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: CalmBluePalette.glassHeaderInk,
                              fontSize: 11.8,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(AppIcons.chevronRight, size: 14, color: accent),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Delicate geometric festive backdrop (starburst arcs for New Year/Diwali,
/// subtle tricolor ribbons for national days, soft dots for celebrations).
class _OccasionMotifPainter extends CustomPainter {
  const _OccasionMotifPainter({
    required this.accent,
    required this.secondary,
    required this.theme,
    required this.phase,
  });

  final Color accent;
  final Color secondary;
  final OccasionTheme theme;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final sway = math.sin(phase * math.pi * 2) * 3.0;
    final pAccent = Paint()
      ..color = accent.withValues(alpha: 0.28)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final pSoft = Paint()
      ..color = secondary.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;

    if (theme == OccasionTheme.patriotic) {
      // Subtle top ribbon arcs in saffron, soft white, and mint.
      final path1 = Path()
        ..moveTo(size.width * 0.52, 0)
        ..quadraticBezierTo(size.width * 0.78, 18 + sway, size.width, 8);
      canvas.drawPath(
        path1,
        Paint()
          ..color = CalmBluePalette.occasionSaffron.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      final path2 = Path()
        ..moveTo(size.width * 0.56, 7)
        ..quadraticBezierTo(size.width * 0.80, 25 + sway, size.width, 15);
      canvas.drawPath(
        path2,
        Paint()
          ..color = CalmBluePalette.glassHeaderInk.withValues(alpha: 0.22)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      final path3 = Path()
        ..moveTo(size.width * 0.60, 14)
        ..quadraticBezierTo(size.width * 0.82, 32 + sway, size.width, 22);
      canvas.drawPath(
        path3,
        Paint()
          ..color = CalmBluePalette.occasionMint.withValues(alpha: 0.32)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      return;
    }

    // Concentric celebratory arc + delicate 4-point star glints on top-right.
    final cx = size.width - 28;
    final cy = 26 + sway * 0.5;
    canvas.drawCircle(Offset(cx, cy), 34, pAccent);
    canvas.drawCircle(
      Offset(cx, cy),
      56,
      pAccent..color = secondary.withValues(alpha: 0.14),
    );

    _drawSpark(canvas, Offset(size.width - 24, 24 + sway * 0.4), 7, accent);
    _drawSpark(
      canvas,
      Offset(size.width - 62, 16 - sway * 0.4),
      4.5,
      secondary,
    );
    _drawSpark(canvas, Offset(size.width - 42, 60 + sway * 0.3), 4, accent);
    canvas.drawCircle(Offset(size.width - 88, 30 + sway * 0.2), 2.5, pSoft);
    canvas.drawCircle(Offset(size.width - 14, 72 - sway * 0.2), 2, pSoft);
  }

  void _drawSpark(Canvas canvas, Offset center, double r, Color color) {
    final path = Path()
      ..moveTo(center.dx, center.dy - r)
      ..quadraticBezierTo(center.dx, center.dy, center.dx + r, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy + r)
      ..quadraticBezierTo(center.dx, center.dy, center.dx - r, center.dy)
      ..quadraticBezierTo(center.dx, center.dy, center.dx, center.dy - r)
      ..close();
    canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.42));
  }

  @override
  bool shouldRepaint(_OccasionMotifPainter old) =>
      old.phase != phase || old.theme != theme || old.accent != accent;
}
