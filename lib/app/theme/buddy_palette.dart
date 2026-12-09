import 'package:flutter/material.dart';

import 'ascent_tokens.dart';
import 'glass_theme.dart';
import 'monochrome_surfaces.dart';

/// Buddy's own look: off-white and ink by day, near-black and soft white by
/// night, over a quiet pearl gradient. The one approved exception to the
/// single Calm Blue palette (CLAUDE.md §3.1), used only inside Buddy so it
/// feels like a different place, a friend's room, not another list.
///
/// Meaning colours (done, due soon, overdue) stay the app's own.
abstract final class BuddyPalette {
  // ── Light ──────────────────────────────────────────────────────────────────
  static const canvas = Color(0xFFF7F6F3);
  static const surface = Color(0xFFFFFFFF);
  static const recessed = Color(0xFFEEEDEA);
  static const separator = Color(0xFFE2E1DD);
  static const ink = Color(0xFF111111);
  static const inkSecondary = Color(0xFF55555A);
  static const inkMuted = Color(0xFF6B6B70);
  static const onInk = Color(0xFFFFFFFF);
  static const tint = Color(0xFFEAE9E6);
  static const outline = Color(0xFF8A8A8E);

  /// Top to bottom: warm paper to a cool pearl.
  static const backdropLight = [
    Color(0xFFFCFBF9),
    Color(0xFFF4F3F0),
    Color(0xFFE8E9EC),
  ];
  static const mistWarm = Color(0xFFFFFFFF);
  static const mistCool = Color(0xFFD5D8DE);

  // ── Dark ───────────────────────────────────────────────────────────────────
  static const darkCanvas = Color(0xFF0C0C0D);
  static const darkSurface = Color(0xFF18181A);
  static const darkRaised = Color(0xFF1F1F22);
  static const darkRecessed = Color(0xFF232326);
  static const darkSeparator = Color(0xFF2C2C30);
  static const darkInk = Color(0xFFF2F2F0);
  static const darkInkSecondary = Color(0xFFB4B4B8);
  static const darkInkMuted = Color(0xFF8E8E93);
  static const darkOnInk = Color(0xFF111111);
  static const darkTint = Color(0xFF26262A);
  static const darkOutline = Color(0xFF6E6E73);

  static const backdropDark = [
    Color(0xFF19191C),
    Color(0xFF111113),
    Color(0xFF09090A),
  ];
  static const darkMist = Color(0xFF3A3A40);
}

/// Buddy's neutrals for the shared controls (composer, buttons, menus).
class BuddySurfaces extends MonochromeSurfaces {
  const BuddySurfaces({required this.dark}) : super.level(dark ? 1 : 0);
  final bool dark;

  @override
  Color get canvas => dark ? BuddyPalette.darkCanvas : BuddyPalette.canvas;
  @override
  Color get surface => dark ? BuddyPalette.darkSurface : BuddyPalette.surface;
  @override
  Color get elevated => dark ? BuddyPalette.darkRaised : BuddyPalette.surface;
  @override
  Color get groupedFill =>
      dark ? BuddyPalette.darkRecessed : BuddyPalette.recessed;
  @override
  Color get primaryText => dark ? BuddyPalette.darkInk : BuddyPalette.ink;
  @override
  Color get secondaryText =>
      dark ? BuddyPalette.darkInkSecondary : BuddyPalette.inkSecondary;
  @override
  Color get tertiaryText =>
      dark ? BuddyPalette.darkInkMuted : BuddyPalette.inkMuted;
  @override
  Color get separator =>
      dark ? BuddyPalette.darkSeparator : BuddyPalette.separator;
  @override
  Color get controlOutline =>
      dark ? BuddyPalette.darkOutline : BuddyPalette.outline;
  @override
  Color get neutralSelection =>
      dark ? BuddyPalette.darkTint : BuddyPalette.tint;
  @override
  Color get pressedFill => groupedFill;
  @override
  Color get disabledText => tertiaryText;
  @override
  Color get actionInk => primaryText;
  @override
  Color get actionFill => primaryText;
  @override
  Color get onActionFill => dark ? BuddyPalette.darkOnInk : BuddyPalette.onInk;

  @override
  BuddySurfaces copyWith({double? darkness}) =>
      BuddySurfaces(dark: (darkness ?? this.darkness) >= .5);

  @override
  MonochromeSurfaces lerp(MonochromeSurfaces? other, double t) =>
      t < .5 ? this : (other ?? this);
}

/// [base] with Buddy's colours swapped in. Everything below reads them
/// through the usual roles (`context.tokens`, `context.glass`), so shared
/// widgets take on the look without knowing about it.
ThemeData buddyTheme(ThemeData base) {
  final dark = base.brightness == Brightness.dark;
  final surfaces = BuddySurfaces(dark: dark);
  final t =
      base.extension<AscentTokens>() ??
      (dark ? AscentTokens.dark : AscentTokens.light);
  final g =
      base.extension<AscentGlass>() ??
      (dark ? AscentGlass.dark : AscentGlass.light);
  final ink = surfaces.primaryText;
  final tokens = AscentTokens(
    canvas: surfaces.canvas,
    surface: surfaces.surface,
    raised: surfaces.elevated,
    recessed: surfaces.groupedFill,
    separator: surfaces.separator,
    label: ink,
    labelSecondary: surfaces.secondaryText,
    labelTertiary: surfaces.tertiaryText,
    action: ink,
    actionFill: ink,
    onAction: surfaces.onActionFill,
    actionTint: surfaces.neutralSelection,
    success: t.success,
    warning: t.warning,
    danger: t.danger,
    star: t.star,
    think: t.think,
    commit: t.commit,
    care: t.care,
    water: t.water,
    money: t.money,
    focus: t.focus,
    region: surfaces.surface,
    line: surfaces.separator,
    lineFaint: surfaces.groupedFill,
    oceanTop: surfaces.separator,
    oceanBottom: surfaces.separator,
    mark: surfaces.neutralSelection,
    zones: t.zones,
  );
  final glass =
      g.copyWith(
            monochrome: surfaces,
            bg: surfaces.canvas,
            fill: surfaces.surface,
            edge: surfaces.separator,
            line: surfaces.separator,
            nav: surfaces.surface,
            clay: ink,
            claySoft: surfaces.neutralSelection,
            slate: ink,
            slateSoft: surfaces.neutralSelection,
            ink: ink,
            inkSecondary: surfaces.secondaryText,
            inkMuted: surfaces.tertiaryText,
          )
          as AscentGlass;
  return base.copyWith(
    scaffoldBackgroundColor: surfaces.canvas,
    colorScheme: base.colorScheme.copyWith(
      primary: ink,
      onPrimary: surfaces.onActionFill,
      surface: surfaces.surface,
      onSurface: ink,
      outline: surfaces.controlOutline,
      outlineVariant: surfaces.separator,
    ),
    textSelectionTheme: base.textSelectionTheme.copyWith(
      cursorColor: ink,
      selectionHandleColor: ink,
      selectionColor: surfaces.neutralSelection,
    ),
    extensions: [
      for (final e in base.extensions.values)
        if (e is! AscentTokens && e is! AscentGlass) e,
      tokens,
      glass,
    ],
  );
}
