import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../core/providers/appearance_provider.dart';
import '../../../app/theme/look_recipe.dart';

/// Overrides dark-mode interior surface, hairline, bar-track, and muted-ink
/// tokens inside a frosted [HomeDarkGlassCard] so bars, circles, rings,
/// dividers, and recessed pills never vanish against translucent blue glass.
ThemeData _withDarkGlassTokens(ThemeData base) {
  final current = base.extension<AscentTokens>() ?? AscentTokens.dark;
  final glassTokens = current.copyWith(
    surface: const Color(0xFF1A2840).withValues(alpha: 0.62),
    raised: const Color(0xFF223350).withValues(alpha: 0.90),
    recessed: Colors.white.withValues(alpha: 0.10),
    separator: Colors.white.withValues(alpha: 0.20),
    line: Colors.white.withValues(alpha: 0.24),
    lineFaint: Colors.white.withValues(alpha: 0.18),
    labelSecondary: const Color(0xFFCCD7E8),
    labelTertiary: const Color(0xFFB3C3D9),
  );
  return base.copyWith(
    extensions: [
      for (final ext in base.extensions.values)
        if (ext is! AscentTokens) ext,
      glassTokens,
    ],
  );
}

/// Real iOS-style frosted liquid-glass surface used across ALL Home cards
/// when **dark mode** is active.
///
/// In light mode, falls back cleanly to [LookRecipe.card] so daytime Home
/// stays crisp and unchanged. In dark mode, scales blur, fill translucency,
/// specular sheen, top catch-light, and rim strength live from
/// [GlassIntensityScope] (`Off` / `Subtle` / `Medium` / `Frosted`), and turns
/// opaque when High Contrast is enabled.
class HomeDarkGlassCard extends StatelessWidget {
  const HomeDarkGlassCard({
    super.key,
    required this.child,
    this.radius,
    this.padding,
    this.onTap,
  });

  final Widget child;
  final double? radius;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final look = LookScope.of(context);
    final r = radius ?? look.radius;
    final borderRadius = BorderRadius.circular(r);

    final inner = padding == null
        ? child
        : Padding(padding: padding!, child: child);
    final wrapped = onTap == null
        ? inner
        : Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: borderRadius,
              onTap: onTap,
              child: inner,
            ),
          );

    if (!isDark) {
      return DecoratedBox(
        decoration: look.card(dark: false).copyWith(borderRadius: borderRadius),
        child: wrapped,
      );
    }

    final highContrast = MediaQuery.highContrastOf(context);
    final intensity = GlassIntensityScope.of(context);
    final solid = highContrast || intensity == GlassIntensity.off;

    if (solid) {
      return Container(
        decoration: BoxDecoration(
          color: CalmBluePalette.darkSurface,
          borderRadius: borderRadius,
          border: Border.all(
            color: highContrast
                ? Colors.white.withValues(alpha: 0.34)
                : CalmBluePalette.darkCardEdge,
            width: 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: wrapped,
      );
    }

    final (sigma, topAlpha, botAlpha, rimAlpha, sheenAlpha, glowAlpha) =
        switch (intensity) {
          GlassIntensity.subtle => (12.0, 0.74, 0.84, 0.16, 0.06, 0.14),
          GlassIntensity.medium => (22.0, 0.56, 0.68, 0.24, 0.10, 0.24),
          GlassIntensity.high => (32.0, 0.42, 0.56, 0.32, 0.14, 0.32),
          GlassIntensity.off => (0.0, 1.0, 1.0, 0.10, 0.0, 0.0),
        };

    final glassContent = Theme(
      data: _withDarkGlassTokens(Theme.of(context)),
      child: wrapped,
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.28),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF1D2C45).withValues(alpha: topAlpha),
                  const Color(0xFF0E1522).withValues(alpha: botAlpha),
                ],
              ),
              borderRadius: borderRadius,
              border: Border.all(
                color: CalmBluePalette.glassHeaderRimLight.withValues(
                  alpha: rimAlpha,
                ),
                width: 1,
              ),
            ),
            child: Stack(
              children: [
                // Subtle top-left-to-bottom-right glass specular sheen.
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: borderRadius,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            CalmBluePalette.glassHeaderInk.withValues(
                              alpha: sheenAlpha,
                            ),
                            Colors.transparent,
                            CalmBluePalette.glassHeaderInk.withValues(
                              alpha: sheenAlpha * 0.28,
                            ),
                          ],
                          stops: const [0.0, 0.48, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
                // Crisp top luminous catch-light hairline — hallmark of iOS glass.
                Positioned(
                  left: r * 0.65,
                  right: r * 0.65,
                  top: 0,
                  child: IgnorePointer(
                    child: Container(
                      height: 1,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            CalmBluePalette.glassHeaderInk.withValues(
                              alpha: glowAlpha,
                            ),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                glassContent,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Recessed frosted glass well decoration for nested tiles/strips sitting
/// inside a [HomeDarkGlassCard] in dark mode.
BoxDecoration homeDarkGlassWellDecoration(
  BuildContext context, {
  double radius = 14,
}) {
  final highContrast = MediaQuery.highContrastOf(context);
  final intensity = GlassIntensityScope.of(context);
  final fillAlpha = highContrast
      ? 0.08
      : switch (intensity) {
          GlassIntensity.off => 0.05,
          GlassIntensity.subtle => 0.055,
          GlassIntensity.medium => 0.075,
          GlassIntensity.high => 0.10,
        };
  final rimAlpha = highContrast
      ? 0.34
      : switch (intensity) {
          GlassIntensity.off => 0.16,
          GlassIntensity.subtle => 0.22,
          GlassIntensity.medium => 0.28,
          GlassIntensity.high => 0.36,
        };
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        CalmBluePalette.glassHeaderInk.withValues(alpha: fillAlpha + 0.02),
        CalmBluePalette.glassHeaderInk.withValues(alpha: fillAlpha * 0.55),
      ],
    ),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: CalmBluePalette.glassHeaderRimLight.withValues(alpha: rimAlpha),
      width: 1,
    ),
  );
}
