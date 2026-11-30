import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../shared/widgets/ascent_logo.dart';

/// Vector art for onboarding, drawn in code so it is crisp at any size,
/// weighs nothing and follows light and dark.

/// A slow aurora: three soft colour clouds drifting over the canvas.
/// Still (one frame) under reduce-motion.
class OnboardingAurora extends StatefulWidget {
  const OnboardingAurora({super.key});

  @override
  State<OnboardingAurora> createState() => _OnboardingAuroraState();
}

class _OnboardingAuroraState extends State<OnboardingAurora>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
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
    final dark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(
          painter: _AuroraPainter(
            phase: _c.value,
            canvas: t.canvas,
            dark: dark,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _AuroraPainter extends CustomPainter {
  _AuroraPainter({
    required this.phase,
    required this.canvas,
    required this.dark,
  });
  final double phase;
  final Color canvas;
  final bool dark;

  @override
  void paint(Canvas c, Size s) {
    c.drawRect(Offset.zero & s, Paint()..color = canvas);
    final a = phase * 2 * math.pi;
    final clouds = [
      (
        CalmBluePalette.cloudBlue,
        Offset(.15 + .08 * math.sin(a), .12 + .05 * math.cos(a)),
        .75,
      ),
      (
        CalmBluePalette.homeGlowAqua,
        Offset(.9 + .06 * math.cos(a), .3 + .07 * math.sin(a)),
        .65,
      ),
      (
        CalmBluePalette.ringFocus,
        Offset(.5 + .1 * math.sin(a + 1), 1.02 + .04 * math.cos(a)),
        .6,
      ),
    ];
    for (final (color, at, r) in clouds) {
      final center = Offset(at.dx * s.width, at.dy * s.height);
      final radius = r * s.shortestSide;
      final alpha = dark ? .16 : .30;
      c.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_AuroraPainter old) =>
      old.phase != phase || old.canvas != canvas || old.dark != dark;
}

/// The logo grows in with a soft halo, and three small dots orbit it.
class OnboardingLogoReveal extends StatefulWidget {
  const OnboardingLogoReveal({super.key, this.size = 96});
  final double size;

  @override
  State<OnboardingLogoReveal> createState() => _OnboardingLogoRevealState();
}

class _OnboardingLogoRevealState extends State<OnboardingLogoReveal>
    with TickerProviderStateMixin {
  late final _in = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final _orbit = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _in.value = 1;
      _orbit.stop();
    } else {
      if (_in.value == 0) _in.forward();
      if (!_orbit.isAnimating) _orbit.repeat();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    _orbit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final box = widget.size * 2;
    return SizedBox(
      width: box,
      height: box,
      child: AnimatedBuilder(
        animation: Listenable.merge([_in, _orbit]),
        builder: (context, _) {
          final v = Curves.easeOutBack.transform(_in.value.clamp(0, 1));
          final fade = Curves.easeOut.transform(_in.value);
          return Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: Size.square(box),
                painter: _OrbitPainter(
                  turn: _orbit.value,
                  reveal: fade,
                  ring: t.action,
                  dot: t.focus,
                ),
              ),
              Opacity(
                opacity: fade,
                child: Transform.scale(
                  scale: .6 + .4 * v,
                  child: AscentLogo(size: widget.size),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  _OrbitPainter({
    required this.turn,
    required this.reveal,
    required this.ring,
    required this.dot,
  });
  final double turn, reveal;
  final Color ring, dot;

  @override
  void paint(Canvas c, Size s) {
    final center = s.center(Offset.zero);
    final r = s.shortestSide * .42;
    c.drawCircle(
      center,
      r * (.85 + .15 * reveal),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = ring.withValues(alpha: .18 * reveal),
    );
    for (var i = 0; i < 3; i++) {
      final a = (turn + i / 3) * 2 * math.pi - math.pi / 2;
      final p = center + Offset(math.cos(a), math.sin(a)) * r;
      c.drawCircle(
        p,
        i == 0 ? 5 : 3.5,
        Paint()..color = (i == 0 ? dot : ring).withValues(alpha: .8 * reveal),
      );
    }
  }

  @override
  bool shouldRepaint(_OrbitPainter old) =>
      old.turn != turn || old.reveal != reveal || old.ring != ring;
}

/// A little phone showing Home in the chosen look; it cross-fades when the
/// look changes.
class OnboardingPhoneMock extends StatelessWidget {
  const OnboardingPhoneMock({super.key, required this.dark});
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final bg = dark ? CalmBluePalette.darkCanvas : CalmBluePalette.canvas;
    final card = dark ? CalmBluePalette.darkSurface : CalmBluePalette.surface;
    final ink = dark ? CalmBluePalette.darkLabel : CalmBluePalette.label;
    final soft = dark
        ? CalmBluePalette.darkSeparator
        : CalmBluePalette.separator;
    final ms = MediaQuery.disableAnimationsOf(context) ? 0 : 300;
    final d = Duration(milliseconds: ms);
    Widget bar(double w, Color c, {double h = 6}) => AnimatedContainer(
      duration: d,
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(999),
      ),
    );
    return Semantics(
      label: dark ? 'Dark look preview' : 'Light look preview',
      child: AnimatedContainer(
        key: const ValueKey('onboarding_phone'),
        duration: d,
        width: 132,
        height: 212,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: soft, width: 3),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(child: bar(34, soft, h: 5)),
            const SizedBox(height: 12),
            bar(60, ink.withValues(alpha: .5)),
            const SizedBox(height: 6),
            bar(84, ink, h: 9),
            const SizedBox(height: 10),
            // The navy summary panel.
            Container(
              height: 46,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(
                  colors: dark
                      ? const [
                          CalmBluePalette.darkSummaryTop,
                          CalmBluePalette.darkSummaryBottom,
                        ]
                      : const [
                          CalmBluePalette.summaryTop,
                          CalmBluePalette.summaryBottom,
                        ],
                ),
              ),
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: CalmBluePalette.ringFocus,
                        width: 3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bar(50, CalmBluePalette.summaryInk, h: 5),
                        const SizedBox(height: 5),
                        bar(34, CalmBluePalette.summaryMuted, h: 4),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < 3; i++) ...[
              AnimatedContainer(
                duration: d,
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 7),
                decoration: BoxDecoration(
                  color: card,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: soft, width: 1.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    bar(40.0 + 14 * i, ink.withValues(alpha: .7), h: 5),
                  ],
                ),
              ),
              const SizedBox(height: 5),
            ],
          ],
        ),
      ),
    );
  }
}

/// A check mark that draws itself inside a ring.
class OnboardingCheck extends StatefulWidget {
  const OnboardingCheck({super.key, this.size = 88});
  final double size;

  @override
  State<OnboardingCheck> createState() => _OnboardingCheckState();
}

class _OnboardingCheckState extends State<OnboardingCheck>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 750),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else if (_c.value == 0) {
      _c.forward();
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
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => CustomPaint(
        size: Size.square(widget.size),
        painter: _CheckPainter(
          progress: Curves.easeOutCubic.transform(_c.value),
          ring: t.success,
          fill: t.success.withValues(alpha: .12),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter({
    required this.progress,
    required this.ring,
    required this.fill,
  });
  final double progress;
  final Color ring, fill;

  @override
  void paint(Canvas c, Size s) {
    final center = s.center(Offset.zero);
    final r = s.shortestSide / 2 - 3;
    c.drawCircle(center, r, Paint()..color = fill);
    final arc = (progress * 1.6).clamp(0.0, 1.0);
    c.drawArc(
      Rect.fromCircle(center: center, radius: r),
      -math.pi / 2,
      arc * 2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = ring,
    );
    final tick = ((progress - .35) / .65).clamp(0.0, 1.0);
    if (tick == 0) return;
    final path = Path()
      ..moveTo(s.width * .3, s.height * .52)
      ..lineTo(s.width * .45, s.height * .66)
      ..lineTo(s.width * .72, s.height * .38);
    final metric = path.computeMetrics().first;
    c.drawPath(
      metric.extractPath(0, metric.length * tick),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = ring,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) => old.progress != progress;
}
