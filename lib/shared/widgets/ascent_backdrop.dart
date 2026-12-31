import 'package:ascent/shared/icons/app_icons.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/buddy_palette.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/glass_theme.dart';
import '../../app/theme/page_shades.dart';

/// Which screen a backdrop belongs to. Each has its own colours and doodle.
enum BackdropTone {
  home,
  homeWhite,
  mind,
  riya,
  things,
  money,
  calm,
  care,
  buddy,
}

/// The page background. In light mode every screen but Buddy wears the
/// white shade the person picked in Make it yours (Arun's call, 15 Dec
/// 2026): a soft top-to-bottom gradient with nothing loud behind the text,
/// plus the faint doodle on Mind and Things. Dark mode and Buddy keep their
/// own gradient with two faint colour clouds. Still (no animation), so it
/// costs nothing while scrolling.
class AscentBackdrop extends StatelessWidget {
  const AscentBackdrop({
    super.key,
    required this.child,
    this.tone = BackdropTone.home,
  });
  final Widget child;
  final BackdropTone tone;

  /// Whether this tone draws the doodle pattern.
  bool get doodle =>
      const {BackdropTone.mind, BackdropTone.things}.contains(tone);

  /// The colour at the bottom edge of [tone]'s backdrop, so a docked input
  /// can fade into the screen instead of sitting on a slab of its own.
  static Color bottomOf(BuildContext context, BackdropTone tone) {
    final dark = context.glass.isDark;
    if (_shaded(tone, dark)) {
      return PageShadeScope.of(context).bottom;
    }
    return _colors(tone, dark).last;
  }

  /// Whether [tone] wears the person's chosen white shade.
  static bool _shaded(BackdropTone tone, bool dark) =>
      !dark && tone != BackdropTone.buddy;

  static List<Color> _colors(BackdropTone tone, bool dark) => switch (tone) {
    BackdropTone.home =>
      dark ? CalmBluePalette.backdropDark : CalmBluePalette.backdropLight,
    BackdropTone.homeWhite =>
      dark ? CalmBluePalette.backdropDark : CalmBluePalette.homePage,
    BackdropTone.mind =>
      dark ? CalmBluePalette.mindDark : CalmBluePalette.mindLight,
    BackdropTone.riya =>
      dark ? CalmBluePalette.riyaDark : CalmBluePalette.riyaLight,
    BackdropTone.things =>
      dark ? CalmBluePalette.thingsDark : CalmBluePalette.thingsLight,
    BackdropTone.money =>
      dark ? CalmBluePalette.moneyDark : CalmBluePalette.moneyLight,
    BackdropTone.calm =>
      dark ? CalmBluePalette.calmDark : CalmBluePalette.calmLight,
    BackdropTone.care =>
      dark ? CalmBluePalette.careDark : CalmBluePalette.careLight,
    BackdropTone.buddy =>
      dark ? BuddyPalette.backdropDark : BuddyPalette.backdropLight,
  };

  @override
  Widget build(BuildContext context) {
    final dark = context.glass.isDark;
    final shaded = _shaded(tone, dark);
    final colors = shaded
        ? PageShadeScope.of(context).colors
        : _colors(tone, dark);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ),
      ),
      child: CustomPaint(
        painter: _BackdropPainter(dark: dark, tone: tone, shaded: shaded),
        child: child,
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter({
    required this.dark,
    required this.tone,
    this.shaded = false,
  });
  final bool dark;
  final BackdropTone tone;

  /// A chosen white shade: no colour clouds, only the doodle where it
  /// belongs.
  final bool shaded;

  static const _mindGlyphs = [
    AppIcons.lightbulbOutline,
    AppIcons.edit,
    AppIcons.favoriteBorder,
    AppIcons.starBorder,
    AppIcons.cloud,
    AppIcons.localFlorist,
    AppIcons.bookmarkBorder,
    AppIcons.musicNote,
    AppIcons.pushPin,
    AppIcons.wbSunny,
  ];
  static const _thingsGlyphs = [
    AppIcons.checkCircleOutline,
    AppIcons.calendarToday,
    AppIcons.schedule,
    AppIcons.starBorder,
    AppIcons.flag,
    AppIcons.timer,
    AppIcons.checklist,
    AppIcons.event,
  ];
  @override
  void paint(Canvas canvas, Size size) {
    void cloud(Color c, Offset center, double r, double a) {
      final rect = Rect.fromCircle(center: center, radius: r);
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              c.withValues(alpha: a),
              c.withValues(alpha: 0),
            ],
          ).createShader(rect),
      );
    }

    if (shaded) {
      _doodle(canvas, size);
      return;
    }
    final w = size.width, h = size.height;
    final a = dark ? .10 : .26;
    // Buddy: a soft sky room. Sky light from the top, a breath of mint on
    // the left and warm peach low down; quiet enough to read over.
    if (tone == BackdropTone.buddy) {
      cloud(
        dark ? BuddyPalette.darkGlowSky : BuddyPalette.glowSky,
        Offset(w * .92, h * .04),
        w * .95,
        dark ? .16 : .30,
      );
      cloud(
        dark ? BuddyPalette.darkGlowMint : BuddyPalette.glowMint,
        Offset(-w * .05, h * .4),
        w * .8,
        dark ? .12 : .22,
      );
      cloud(
        dark ? BuddyPalette.darkGlowPeach : BuddyPalette.glowPeach,
        Offset(w * .85, h * .9),
        w * .85,
        dark ? .10 : .24,
      );
      return;
    }
    // Home in dark mode: deep nocturnal ambient light pools (cobalt, teal, dusk)
    // so every frosted iOS liquid-glass card refracts real depth as you scroll.
    if (dark && (tone == BackdropTone.homeWhite || tone == BackdropTone.home)) {
      cloud(
        CalmBluePalette.glassHeaderCobalt,
        Offset(w * 0.90, h * 0.14),
        w * 0.85,
        0.34,
      );
      cloud(
        CalmBluePalette.glassHeaderTeal,
        Offset(w * 0.06, h * 0.34),
        w * 0.78,
        0.30,
      );
      cloud(
        CalmBluePalette.glassHeaderDusk,
        Offset(w * 0.88, h * 0.56),
        w * 0.82,
        0.26,
      );
      cloud(
        CalmBluePalette.glassHeaderCobalt,
        Offset(w * 0.12, h * 0.78),
        w * 0.84,
        0.28,
      );
      cloud(
        CalmBluePalette.glassHeaderTeal,
        Offset(w * 0.78, h * 0.95),
        w * 0.72,
        0.22,
      );
      return;
    }
    // Home: a white-to-sky blend with two soft glows (sky and aqua), no
    // doodle, nothing loud behind the text.
    if (tone == BackdropTone.home) {
      cloud(
        CalmBluePalette.homeGlowSky,
        Offset(w * .95, h * .04),
        w * .95,
        dark ? .08 : .55,
      );
      cloud(
        CalmBluePalette.homeGlowAqua,
        Offset(-w * .05, h * .42),
        w * .85,
        dark ? .05 : .45,
      );
      return;
    }
    if (tone == BackdropTone.calm) {
      cloud(
        CalmBluePalette.calmGlowSky,
        Offset(w * .95, h * .02),
        w * .9,
        dark ? .06 : .45,
      );
      cloud(
        CalmBluePalette.calmGlowWarm,
        Offset(w * .02, h * .6),
        w * .8,
        dark ? .03 : .3,
      );
      return;
    }
    if (tone == BackdropTone.care) {
      cloud(
        CalmBluePalette.careGlowRose,
        Offset(w * .92, h * .02),
        w * .9,
        dark ? .06 : .5,
      );
      cloud(
        CalmBluePalette.careGlowPeach,
        Offset(w * .05, h * .58),
        w * .8,
        dark ? .04 : .35,
      );
      return;
    }
    // Money: a mint glow at the top and a faint warm one lower down.
    if (tone == BackdropTone.money) {
      cloud(
        CalmBluePalette.moneyGlowMint,
        Offset(w * .9, h * .02),
        w * .9,
        dark ? .07 : .5,
      );
      cloud(
        CalmBluePalette.moneyGlowGold,
        Offset(w * .05, h * .55),
        w * .8,
        dark ? .04 : .35,
      );
      return;
    }
    final (cloudA, cloudB) = switch (tone) {
      BackdropTone.home => (
        CalmBluePalette.cloudBlue,
        CalmBluePalette.cloudLilac,
      ),
      BackdropTone.homeWhite => (
        CalmBluePalette.cloudBlue,
        CalmBluePalette.cloudBlue,
      ),
      BackdropTone.mind => (
        CalmBluePalette.mindCloudA,
        CalmBluePalette.mindCloudB,
      ),
      BackdropTone.riya => (
        CalmBluePalette.riyaCloudA,
        CalmBluePalette.riyaCloudB,
      ),
      BackdropTone.things ||
      BackdropTone.money ||
      BackdropTone.calm ||
      BackdropTone.care ||
      BackdropTone.buddy => (
        CalmBluePalette.thingsCloudA,
        CalmBluePalette.thingsCloudB,
      ),
    };
    cloud(cloudA, Offset(w * .9, h * .1), w * .8, a);
    cloud(cloudB, Offset(w * .05, h * .6), w * .7, a * .8);
    _doodle(canvas, size);
  }

  /// The faint glyph wallpaper. Only Mind and Things wear it.
  void _doodle(Canvas canvas, Size size) {
    if (tone != BackdropTone.mind && tone != BackdropTone.things) return;
    final w = size.width, h = size.height;
    final ink = switch (tone) {
      BackdropTone.mind =>
        dark ? CalmBluePalette.mindDoodleDark : CalmBluePalette.mindDoodleLight,
      _ =>
        dark
            ? CalmBluePalette.thingsDoodleDark
            : CalmBluePalette.thingsDoodleLight,
    };
    final glyphs = switch (tone) {
      BackdropTone.mind => _mindGlyphs,
      _ => _thingsGlyphs,
    };
    const cell = 64.0;
    var i = 0;
    for (var y = 18.0; y < h; y += cell) {
      final row = (y / cell).round();
      for (var x = (row.isOdd ? cell / 2 : 0) + 14.0; x < w; x += cell) {
        final glyph = glyphs[(i * 7 + row) % glyphs.length];
        final tp = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(glyph.codePoint),
            style: TextStyle(
              fontFamily: glyph.fontFamily,
              package: glyph.fontPackage,
              fontSize: 19,
              color: ink,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(((i % 5) - 2) * math.pi / 18);
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
        i++;
      }
    }
  }

  @override
  bool shouldRepaint(_BackdropPainter old) =>
      old.dark != dark || old.tone != tone || old.shaded != shaded;
}
