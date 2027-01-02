import 'dart:math' as math;

import 'package:flutter/material.dart' hide DayPeriod;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_icon.dart';
import '../../../shared/widgets/ascent_logo.dart';
import '../../calendar/your_days.dart';
import '../model/home_day.dart' show DayPeriod, dayPeriodAt;
import '../widgets/home_weather.dart';
import 'home_header_v7.dart';

class GlassTopBar extends ConsumerWidget {
  const GlassTopBar({super.key, this.initial});
  final String? initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final dateStr = DateFormat('EEE d MMM').format(now);
    final current =
        ref.watch(homeWeatherProvider).value?['current']
            as Map<String, dynamic>?;
    final temp = current == null
        ? null
        : '${(current['temperature_2m'] as num).round()}°';
    final appDark = HomeAppBrightnessScope.of(context);

    return Row(
      children: [
        const AscentLogo(
          key: ValueKey('home_brand_mark'),
          size: 32,
          borderRadius: 9,
          showShadow: false,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: InkWell(
            key: const ValueKey('home_date'),
            borderRadius: BorderRadius.circular(999),
            onTap: () {
              AscentHaptics.selectionClick();
              showYourDays(context);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderTileIdle,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: CalmBluePalette.glassHeaderRimDark,
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    AppIcons.calendarToday,
                    size: 13,
                    color: CalmBluePalette.glassHeaderInkSoft,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      temp == null ? dateStr : '$dateStr · $temp',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.meta.copyWith(
                        color: CalmBluePalette.glassHeaderInk,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        if (temp == null)
          InkWell(
            key: const ValueKey('home_weather'),
            borderRadius: BorderRadius.circular(999),
            onTap: () {
              AscentHaptics.selectionClick();
              showWeatherForecastSheet(context);
            },
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderTileIdle,
                shape: BoxShape.circle,
                border: Border.all(color: CalmBluePalette.glassHeaderRimDark),
              ),
              child: Icon(
                AppIcons.wbSunny,
                size: 15,
                color: CalmBluePalette.glassHeaderInkSoft,
              ),
            ),
          ),
        const Spacer(),
        InkWell(
          key: const ValueKey('home_theme_toggle'),
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            AscentHaptics.selectionClick();
            ref
                .read(themeModeProvider.notifier)
                .setThemeMode(appDark ? ThemeMode.light : ThemeMode.dark);
          },
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: CalmBluePalette.glassHeaderTileIdle,
              shape: BoxShape.circle,
              border: Border.all(color: CalmBluePalette.glassHeaderRimDark),
            ),
            child: AscentIcon(
              appDark ? AscentGlyph.sun : AscentGlyph.moon,
              size: 16,
              color: CalmBluePalette.glassHeaderInkSoft,
            ),
          ),
        ),
        const SizedBox(width: 7),
        InkWell(
          key: const ValueKey('home_avatar'),
          borderRadius: BorderRadius.circular(999),
          onTap: () {
            AscentHaptics.selectionClick();
            context.go(AscentTabs.you);
          },
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: CalmBluePalette.glassHeaderTileActive,
              shape: BoxShape.circle,
              border: Border.all(color: CalmBluePalette.glassHeaderRimLight),
            ),
            child: Text(
              initial?.toUpperCase() ?? 'A',
              style: AscentTextStyles.meta.copyWith(
                color: CalmBluePalette.glassHeaderInk,
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Subtle, living chromatic liquid glass aurora drift inside the Home header,
/// shifting calmly with the time of day (zero neon, zero idle drain when hidden).
class ChromaticGlassPainter extends CustomPainter {
  const ChromaticGlassPainter({
    required this.t,
    required this.dark,
    this.period,
  });
  final double t;
  final bool dark;
  final DayPeriod? period;

  @override
  void paint(Canvas canvas, Size size) {
    final shift = (t - 0.5) * 0.14;
    final alphaScale = dark ? 0.50 : 0.78;
    final activePeriod = period ?? dayPeriodAt(DateTime.now());

    // Gentle time-of-day atmospheric color harmony (strictly palette tokens).
    final (orbA, orbB, orbC) = switch (activePeriod) {
      DayPeriod.morning => (
        CalmBluePalette.glassHeaderCobalt,
        CalmBluePalette.glassHeaderTeal,
        CalmBluePalette.occasionSky,
      ),
      DayPeriod.afternoon => (
        CalmBluePalette.glassHeaderCobalt,
        CalmBluePalette.glassHeaderTeal,
        CalmBluePalette.glassHeaderDusk,
      ),
      DayPeriod.evening => (
        CalmBluePalette.glassHeaderDusk,
        CalmBluePalette.glassHeaderCobalt,
        CalmBluePalette.occasionSaffron,
      ),
      DayPeriod.night => (
        CalmBluePalette.glassHeaderBaseLight,
        CalmBluePalette.glassHeaderCobalt,
        CalmBluePalette.glassHeaderTeal,
      ),
    };

    void orb(Offset center, double radius, Color color, double alpha) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha * alphaScale),
            color.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }

    orb(
      Offset(size.width * (0.18 + shift), size.height * 0.12),
      size.width * 0.72,
      orbA,
      0.72,
    );
    orb(
      Offset(
        size.width * (0.86 - shift * 0.8),
        size.height * (0.34 + math.sin(t * math.pi) * 0.08),
      ),
      size.width * 0.56,
      orbB,
      0.56,
    );
    orb(
      Offset(size.width * (0.62 + shift * 0.5), size.height * 0.92),
      size.width * 0.58,
      orbC,
      activePeriod == DayPeriod.evening ? 0.24 : 0.36,
    );
  }

  @override
  bool shouldRepaint(covariant ChromaticGlassPainter old) =>
      old.t != t || old.dark != dark || old.period != period;
}
