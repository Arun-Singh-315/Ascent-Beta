import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/trip_itinerary.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/motion/ascent_motion.dart';
import '../../../shared/widgets/ascent_press_feedback.dart';
import '../../../shared/widgets/ascent_switch.dart';

/// Shared icon lookup for every [TripPurpose] across the redesigned Travel OS.
IconData tripPurposeIcon(TripPurpose purpose) => switch (purpose) {
  TripPurpose.vacation => AppIcons.mapPin,
  TripPurpose.wedding => AppIcons.favorite,
  TripPurpose.work => AppIcons.badge,
  TripPurpose.family => AppIcons.home,
  TripPurpose.pilgrimage => AppIcons.star,
  TripPurpose.medical => AppIcons.medicalServices,
  TripPurpose.roadTrip => AppIcons.taxi,
  TripPurpose.event => AppIcons.ticket,
  TripPurpose.custom => AppIcons.checklist,
};

/// Crisp Apple-white (`#FFFFFF` light / `#0A0F17` dark) shell for every
/// redesigned Travel screen. Fixes status-bar icon contrast automatically via
/// [AnnotatedRegion<SystemUiOverlayStyle>].
class TravelPageShell extends StatelessWidget {
  const TravelPageShell({
    super.key,
    required this.body,
    this.title,
    this.eyebrow,
    this.onBack,
    this.trailing,
    this.footer,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpace.s16),
    this.scrollable = false,
  });

  final Widget body;
  final String? title;
  final String? eyebrow;
  final VoidCallback? onBack;
  final List<Widget>? trailing;
  final Widget? footer;
  final EdgeInsetsGeometry padding;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final back =
        onBack ??
        () {
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).maybePop();
          } else {
            context.go('/travel');
          }
        };

    final content = Padding(padding: padding, child: body);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: tr.page,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Clean, balanced single-row top bar on pure Apple white.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.s12,
                  AppSpace.s6,
                  AppSpace.s12,
                  AppSpace.s6,
                ),
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: AppSpace.s8),
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: Material(
                            color: tr.wash,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () {
                                AscentHaptics.selectionClick();
                                back();
                              },
                              child: SizedBox(
                                width: 38,
                                height: 38,
                                child: Tooltip(
                                  message: 'Back',
                                  child: Icon(
                                    AppIcons.arrowBack,
                                    size: 19,
                                    color: t.label,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (title != null || eyebrow != null)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (eyebrow != null)
                              Text(
                                eyebrow!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  color: t.labelSecondary,
                                  fontWeight: FontWeight.w500,
                                  fontSize: 12,
                                  letterSpacing: 0.1,
                                ),
                              ),
                            if (title != null)
                              Text(
                                title!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.section.copyWith(
                                  color: t.label,
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.4,
                                ),
                              ),
                          ],
                        ),
                      )
                    else
                      const Spacer(),
                    ...?trailing,
                  ],
                ),
              ),
              Expanded(
                child: scrollable
                    ? SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        child: content,
                      )
                    : content,
              ),
              if (footer != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.s16,
                    AppSpace.s10,
                    AppSpace.s16,
                    AppSpace.s14,
                  ),
                  decoration: BoxDecoration(
                    color: tr.page,
                    border: Border(
                      top: BorderSide(color: tr.line.withValues(alpha: 0.9)),
                    ),
                  ),
                  child: footer!,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Crisp pure-white elevated surface card with modern tonal lift (soft
/// two-layer ambient shadow in light mode, whisper-subtle edge, and tactile
/// spring press feedback instead of heavy wireframe boxes).
class TravelWhiteCard extends StatelessWidget {
  const TravelWhiteCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.s14),
    this.onTap,
    this.radius = 20,
    this.tinted = false,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final double radius;
  final bool tinted;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final tr = context.travel;
    final t = context.tokens;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final r = BorderRadius.circular(radius);

    final bg = tinted ? tr.wash : tr.card;
    final edge = borderColor;

    final card = Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: r,
        border: Border.all(
          color: edge ?? tr.line.withValues(alpha: isDark ? 0.9 : 0.6),
          width: edge != null ? 1.0 : 0.75,
        ),
        boxShadow: isDark || tinted
            ? null
            : [
                BoxShadow(
                  color: t.label.withValues(alpha: 0.042),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
                BoxShadow(
                  color: t.label.withValues(alpha: 0.022),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ],
      ),
      child: Material(
        color: AppPalette.transparent,
        borderRadius: r,
        clipBehavior: Clip.antiAlias,
        child: onTap == null
            ? Padding(padding: padding, child: child)
            : InkWell(
                onTap: () {
                  AscentHaptics.lightImpact();
                  onTap!();
                },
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

/// Architectural Harbor Navy boarding-pass hero panel (Flighty × Apple Wallet)
/// with delicate meridian arcs, top catch-light hairline, layered ambient
/// depth, and tactile spring press feedback.
class TravelHeroCard extends StatelessWidget {
  const TravelHeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.s18),
    this.onTap,
    this.showArcArt = true,
    this.radius = 24,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool showArcArt;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tr = context.travel;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final r = BorderRadius.circular(radius);

    final card = Container(
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tr.heroTop,
            Color.lerp(tr.heroTop, tr.heroBottom, 0.55)!,
            tr.heroBottom,
          ],
          stops: const [0.0, 0.45, 1.0],
        ),
        border: Border.all(
          color: tr.heroInk.withValues(alpha: isDark ? 0.14 : 0.12),
          width: 0.9,
        ),
        boxShadow: isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
              ]
            : [
                BoxShadow(
                  color: tr.heroTop.withValues(alpha: 0.24),
                  blurRadius: 28,
                  offset: const Offset(0, 14),
                ),
                BoxShadow(
                  color: tr.heroTop.withValues(alpha: 0.08),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: Stack(
          children: [
            if (showArcArt)
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _HeroBackdropPainter(
                      lineColor: tr.heroInk.withValues(alpha: 0.075),
                      glowColor: tr.heroInk.withValues(alpha: 0.085),
                    ),
                  ),
                ),
              ),
            // Crisp specular top catch-light hairline.
            Positioned(
              left: 24,
              right: 24,
              top: 0,
              child: IgnorePointer(
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        tr.heroInk.withValues(alpha: 0),
                        tr.heroInk.withValues(alpha: 0.28),
                        tr.heroInk.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Material(
              color: AppPalette.transparent,
              child: onTap == null
                  ? Padding(padding: padding, child: child)
                  : InkWell(
                      onTap: () {
                        AscentHaptics.lightImpact();
                        onTap!();
                      },
                      splashColor: tr.heroInk.withValues(alpha: 0.08),
                      highlightColor: tr.heroInk.withValues(alpha: 0.04),
                      child: Padding(padding: padding, child: child),
                    ),
            ),
          ],
        ),
      ),
    );
    if (onTap == null) return card;
    return AscentPressFeedback(child: card);
  }
}

class _HeroBackdropPainter extends CustomPainter {
  const _HeroBackdropPainter({
    required this.lineColor,
    required this.glowColor,
  });

  final Color lineColor;
  final Color glowColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Architectural concentric meridian rings in the upper-right corner.
    final ringPaint = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    final center = Offset(size.width * 0.94, size.height * 0.10);
    canvas.drawCircle(center, size.height * 0.42, ringPaint);
    canvas.drawCircle(center, size.height * 0.68, ringPaint);
    canvas.drawCircle(center, size.height * 0.94, ringPaint);

    // Subtle diagonal light sheen.
    final glowPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.82, -0.78),
        radius: 1.05,
        colors: [glowColor, glowColor.withValues(alpha: 0)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, glowPaint);
  }

  @override
  bool shouldRepaint(covariant _HeroBackdropPainter oldDelegate) =>
      oldDelegate.lineColor != lineColor || oldDelegate.glowColor != glowColor;
}

/// Interactive curved great-circle boarding-pass route arc that smoothly
/// animates along a quadratic Bézier curve with tangent-rotated transport icon,
/// tabular station/airport codes, and an optional live pulsing endpoint.
class TravelRouteArc extends StatelessWidget {
  const TravelRouteArc({
    super.key,
    required this.fromLabel,
    required this.toLabel,
    this.fromCode = 'YOU',
    this.toCode,
    this.onDark = true,
    this.icon = AppIcons.flightTakeoff,
    this.progress = 0.52,
    this.live = false,
  });

  final String fromLabel;
  final String toLabel;
  final String fromCode;
  final String? toCode;
  final bool onDark;
  final IconData icon;
  final double progress;
  final bool live;

  static String deriveCode(String city) {
    final cleaned = city.trim().replaceAll(RegExp(r'[^A-Za-z ]'), '');
    if (cleaned.isEmpty) return 'DST';
    final words = cleaned
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.length >= 2) {
      final code =
          '${words[0][0]}${words[1][0]}${words[1].length > 1
              ? words[1][1]
              : words[0].length > 1
              ? words[0][1]
              : ''}';
      return code.toUpperCase().padRight(3, 'X').substring(0, 3);
    }
    final w = words.first.toUpperCase();
    return w.length >= 3 ? w.substring(0, 3) : w.padRight(3, 'X');
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.travel;
    final t = context.tokens;
    final ink = onDark ? tr.heroInk : t.label;
    final muted = onDark ? tr.heroMuted : t.labelSecondary;
    final trail = onDark ? tr.heroInk.withValues(alpha: 0.24) : t.separator;
    final activeColor = onDark
        ? (live ? t.success : tr.heroInk)
        : (live ? t.success : t.action);
    final destCode = toCode ?? deriveCode(toLabel);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final targetT = progress.clamp(0.12, 0.88);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fromCode,
                maxLines: 1,
                style: AscentTextStyles.tabular(AscentTextStyles.greeting)
                    .copyWith(
                      color: ink,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                    ),
              ),
              const SizedBox(height: 1),
              Text(
                fromLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.meta.copyWith(color: muted),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 3,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.s6),
            child: TweenAnimationBuilder<double>(
              key: ValueKey('$fromCode->$destCode'),
              tween: Tween(begin: reduceMotion ? targetT : 0.12, end: targetT),
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 520),
              curve: Curves.easeOutCubic,
              builder: (_, value, _) => SizedBox(
                height: 36,
                child: LayoutBuilder(
                  builder: (_, constraints) {
                    final w = constraints.maxWidth;
                    final h = constraints.maxHeight;
                    final p0 = Offset(6, h - 8);
                    final p2 = Offset(w - 6, h - 8);
                    final p1 = Offset(w / 2, -6);

                    Offset pointAt(double u) {
                      final iu = 1 - u;
                      return Offset(
                        iu * iu * p0.dx + 2 * iu * u * p1.dx + u * u * p2.dx,
                        iu * iu * p0.dy + 2 * iu * u * p1.dy + u * u * p2.dy,
                      );
                    }

                    final marker = pointAt(value);
                    final ahead = pointAt((value + 0.02).clamp(0.0, 1.0));
                    final angle = math.atan2(
                      ahead.dy - marker.dy,
                      ahead.dx - marker.dx,
                    );

                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _CurvedRoutePainter(
                              trackColor: trail,
                              activeColor: activeColor,
                              progress: value,
                            ),
                          ),
                        ),
                        if (live)
                          Positioned(
                            left: marker.dx - 14,
                            top: marker.dy - 14,
                            child: AscentLivePulse(
                              color: activeColor,
                              size: 8,
                              active: true,
                            ),
                          ),
                        Positioned(
                          left: marker.dx - 9,
                          top: marker.dy - 9,
                          child: Transform.rotate(
                            angle: angle,
                            child: Icon(
                              icon,
                              size: 17,
                              color: onDark ? tr.heroInk : activeColor,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
        Flexible(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.25),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: Text(
                  destCode,
                  key: ValueKey(destCode),
                  maxLines: 1,
                  style: AscentTextStyles.tabular(AscentTextStyles.greeting)
                      .copyWith(
                        color: ink,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                ),
              ),
              const SizedBox(height: 1),
              Text(
                toLabel.trim().isEmpty ? 'Next city' : toLabel.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: AscentTextStyles.meta.copyWith(color: muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CurvedRoutePainter extends CustomPainter {
  const _CurvedRoutePainter({
    required this.trackColor,
    required this.activeColor,
    required this.progress,
  });

  final Color trackColor;
  final Color activeColor;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final p0 = Offset(6, size.height - 8);
    final p2 = Offset(size.width - 6, size.height - 8);
    final p1 = Offset(size.width / 2, -6);

    final path = Path()
      ..moveTo(p0.dx, p0.dy)
      ..quadraticBezierTo(p1.dx, p1.dy, p2.dx, p2.dy);

    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final total = metric.length;

    // Dashed future arc.
    final dashPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    const dashLen = 4.0;
    const gap = 4.5;
    var d = 0.0;
    while (d < total) {
      final segEnd = math.min(d + dashLen, total);
      canvas.drawPath(metric.extractPath(d, segEnd), dashPaint);
      d += dashLen + gap;
    }

    // Solid traveled arc up to current progress.
    final activeLen = total * progress.clamp(0.0, 1.0);
    if (activeLen > 0) {
      final activePaint = Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(metric.extractPath(0, activeLen), activePaint);
    }

    // Origin hollow dot.
    canvas.drawCircle(
      p0,
      3.5,
      Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
    // Destination filled dot.
    canvas.drawCircle(
      p2,
      3.5,
      Paint()
        ..color = progress >= 0.99 ? activeColor : trackColor
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _CurvedRoutePainter oldDelegate) =>
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.progress != progress;
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    const dashW = 4.0;
    const gap = 4.5;
    var x = 4.0;
    while (x < size.width - 4) {
      final end = math.min(x + dashW, size.width - 4);
      canvas.drawLine(Offset(x, y), Offset(end, y), paint);
      x += dashW + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Authentic Apple Wallet perforation divider with side semicircular cutouts
/// matching the surrounding page canvas and a crisp dashed tear line.
class TravelTicketDivider extends StatelessWidget {
  const TravelTicketDivider({super.key, this.onDark = true});
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final tr = context.travel;
    final color = onDark ? tr.heroInk.withValues(alpha: 0.2) : tr.line;
    return SizedBox(
      height: 18,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: const Size(double.infinity, 18),
            painter: _DashedLinePainter(color: color),
          ),
          // Perforation side notches extending cleanly to the card edges.
          Positioned(
            left: -26,
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(color: tr.page, shape: BoxShape.circle),
            ),
          ),
          Positioned(
            right: -26,
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(color: tr.page, shape: BoxShape.circle),
            ),
          ),
        ],
      ),
    );
  }
}

/// Translucent pill badge for inside [TravelHeroCard], with optional live
/// breathing indicator dot.
class TravelHeroPill extends StatelessWidget {
  const TravelHeroPill({
    super.key,
    required this.label,
    this.icon,
    this.live = false,
  });

  final String label;
  final IconData? icon;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final tr = context.travel;
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: tr.heroPill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tr.heroInk.withValues(alpha: live ? 0.26 : 0.14),
          width: 0.8,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (live) ...[
            AscentLivePulse(color: t.success, size: 6, active: true),
            const SizedBox(width: 2),
          ] else if (icon != null) ...[
            Icon(icon, size: 12, color: tr.heroInk),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: tr.heroInk,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact pill badge reading purely from `context.tokens`.
class TravelTag extends StatelessWidget {
  const TravelTag({
    super.key,
    required this.label,
    this.icon,
    this.tone = TravelTagTone.neutral,
  });

  final String label;
  final IconData? icon;
  final TravelTagTone tone;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final (fg, bg) = switch (tone) {
      TravelTagTone.accent => (t.action, t.actionTint),
      TravelTagTone.success => (t.success, t.success.withValues(alpha: 0.12)),
      TravelTagTone.warning => (t.warning, t.warning.withValues(alpha: 0.12)),
      TravelTagTone.danger => (t.danger, t.danger.withValues(alpha: 0.12)),
      TravelTagTone.neutral => (t.labelSecondary, t.recessed),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AscentTextStyles.meta.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum TravelTagTone { neutral, accent, success, warning, danger }

/// Crisp tracked section header with optional trailing label or action.
class TravelSectionLabel extends StatelessWidget {
  const TravelSectionLabel({super.key, required this.label, this.trailing});

  final String label;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Row(
      children: [
        Expanded(
          child: Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.eyebrow.copyWith(
              color: t.labelSecondary,
              letterSpacing: 1.0,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

/// Slim animated horizontal progress bar used inside cockpit tiles & heroes.
class TravelMiniProgress extends StatelessWidget {
  const TravelMiniProgress({
    super.key,
    required this.value,
    this.color,
    this.trackColor,
    this.height = 4,
  });

  final double value;
  final Color? color;
  final Color? trackColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final clamped = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: height,
        color: trackColor ?? t.recessed,
        alignment: Alignment.centerLeft,
        child: AnimatedFractionallySizedBox(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          widthFactor: clamped,
          child: Container(
            decoration: BoxDecoration(
              color: color ?? t.action,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    );
  }
}

/// Chapter step bar with labels for the consolidated 4-chapter setup flow.
class TravelStepTrack extends StatelessWidget {
  const TravelStepTrack({
    super.key,
    required this.total,
    required this.current,
    this.labels,
  });

  final int total;
  final int current;
  final List<String>? labels;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (var i = 0; i < total; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  height: 4,
                  decoration: BoxDecoration(
                    color: i < current
                        ? t.success
                        : i == current
                        ? t.action
                        : t.separator,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (labels != null && labels!.length == total) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              for (var i = 0; i < total; i++)
                Expanded(
                  child: Text(
                    labels![i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: i == 0
                        ? TextAlign.start
                        : i == total - 1
                        ? TextAlign.end
                        : TextAlign.center,
                    style: AscentTextStyles.meta.copyWith(
                      fontSize: 11,
                      fontWeight: i == current
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: i == current
                          ? t.action
                          : i < current
                          ? t.success
                          : t.labelTertiary,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Tappable interactive pill chip used for smart quick-picks & style selectors.
class TravelQuickChip extends StatelessWidget {
  const TravelQuickChip({
    super.key,
    required this.label,
    this.icon,
    this.selected = false,
    required this.onTap,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final tr = context.travel;
    return Material(
      color: selected ? t.action : tr.card,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: () {
          AscentHaptics.selectionClick();
          onTap();
        },
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? t.action : tr.line, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: selected ? t.onAction : t.action),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.meta.copyWith(
                    color: selected ? t.onAction : t.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean switch row powered by Ascent's shared [AscentSwitch] — replaces raw
/// `SwitchListTile.adaptive` across all redesigned Travel screens.
class TravelSwitchRow extends StatelessWidget {
  const TravelSwitchRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: AppGeometry.roundedr12,
      onTap: () {
        AscentHaptics.selectionClick();
        onChanged(!value);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.s6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: AscentTextStyles.label.copyWith(
                      color: t.label,
                      fontSize: 14,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 1),
                    Text(
                      subtitle!,
                      style: AscentTextStyles.meta.copyWith(
                        color: t.labelSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppSpace.s8),
            AscentSwitch(
              value: value,
              onChanged: (v) {
                AscentHaptics.selectionClick();
                onChanged(v);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Clean 1-line compact row with icon, title, subtitle & trailing chevron.
class TravelCompactRow extends StatelessWidget {
  const TravelCompactRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.trailingColor,
    this.onTap,
    this.showChevron = true,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? trailingText;
  final Color? trailingColor;
  final VoidCallback? onTap;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return InkWell(
      borderRadius: AppGeometry.roundedr12,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.s12,
            vertical: AppSpace.s8,
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: t.actionTint,
                  borderRadius: AppGeometry.roundedr10,
                ),
                child: Icon(icon, size: 18, color: t.action),
              ),
              const SizedBox(width: AppSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.label.copyWith(color: t.label),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelSecondary,
                        ),
                      ),
                  ],
                ),
              ),
              if (trailingText != null) ...[
                const SizedBox(width: AppSpace.s8),
                Text(
                  trailingText!,
                  maxLines: 1,
                  style: AscentTextStyles.meta.copyWith(
                    color: trailingColor ?? t.labelSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (showChevron && onTap != null) ...[
                const SizedBox(width: 2),
                Icon(AppIcons.chevronRight, size: 18, color: t.labelTertiary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
