import 'package:flutter/material.dart';

import 'ascent_tokens.dart';
import 'glass_theme.dart';
import 'monochrome_surfaces.dart';

/// Buddy's own look: a soft sky room. A gentle sky-to-mint-to-peach
/// gradient behind see-through cards, every card, chip and field outlined
/// with a clear 1 px border so nothing floats loose, and a friendly blue for
/// what you can tap. The one approved exception to the single Calm Blue
/// palette (docs/DESIGN_SYSTEM.md §3.1), used only inside Buddy so it feels like its own
/// place, a friend's room, not another list. No purple anywhere.
///
/// Meaning colours (done, due soon, overdue) stay the app's own.
abstract final class BuddyPalette {
  // ── Light ──────────────────────────────────────────────────────────────────
  static const canvas = Color(0xFFEEF4FB);

  /// Cards are see-through so the sky shows; the border holds their shape.
  static const surface = Color(0xC7FFFFFF);
  static const raised = Color(0xFFFFFFFF);
  static const recessed = Color(0xFFE3ECF6);
  static const separator = Color(0xFFC6D5E8);
  static const ink = Color(0xFF16233A);
  static const inkSecondary = Color(0xFF46566E);
  static const inkMuted = Color(0xFF56667E);
  static const action = Color(0xFF2F68C8);
  static const onAction = Color(0xFFFFFFFF);
  static const tint = Color(0xFFE1EBFA);
  static const outline = Color(0xFF6F8DBA);

  /// Top to bottom: morning sky, a breath of mint, warm peach.
  static const backdropLight = [
    Color(0xFFE6EDF5),
    Color(0xFFEEF3F2),
    Color(0xFFF5F0EB),
  ];
  static const glowSky = Color(0xFFB4CBE2);
  static const glowMint = Color(0xFFB2D0CB);
  static const glowPeach = Color(0xFFE6CDBD);

  /// Buddy's field edge: dusty sky, sage and clay. Coloured but matte.
  static const mark = [Color(0xFF6C8DB8), Color(0xFF6F9D96), Color(0xFFC39A84)];

  /// Buddy's round mark: one flat, dusty blue. No gradient, no shine.
  static const markFill = Color(0xFF5878A3);

  // ── Dark ───────────────────────────────────────────────────────────────────
  static const darkCanvas = Color(0xFF0F1624);
  static const darkSurface = Color(0xCC1A2334);
  static const darkRaised = Color(0xFF1E2838);
  static const darkRecessed = Color(0xFF222D40);
  static const darkSeparator = Color(0xFF33425A);
  static const darkInk = Color(0xFFE8EDF5);
  static const darkInkSecondary = Color(0xFFAEB9CA);
  static const darkInkMuted = Color(0xFF8C99AD);
  static const darkAction = Color(0xFF8EB1EC);
  static const darkActionFill = Color(0xFF3A66B8);
  static const darkOnAction = Color(0xFFFFFFFF);
  static const darkTint = Color(0xFF1B2A42);
  static const darkOutline = Color(0xFF6E86AA);

  static const backdropDark = [
    Color(0xFF14213A),
    Color(0xFF0F1A26),
    Color(0xFF1A1620),
  ];
  static const darkGlowSky = Color(0xFF2C4E80);
  static const darkGlowMint = Color(0xFF1F5C57);
  static const darkGlowPeach = Color(0xFF5A3A2E);
}

/// Buddy's surfaces for the shared controls (composer, buttons, menus).
class BuddySurfaces extends MonochromeSurfaces {
  const BuddySurfaces({required this.dark}) : super.level(dark ? 1 : 0);
  final bool dark;

  @override
  Color get canvas => dark ? BuddyPalette.darkCanvas : BuddyPalette.canvas;
  @override
  Color get surface => dark ? BuddyPalette.darkSurface : BuddyPalette.surface;
  @override
  Color get elevated => dark ? BuddyPalette.darkRaised : BuddyPalette.raised;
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
  Color get actionInk => dark ? BuddyPalette.darkAction : BuddyPalette.action;
  @override
  Color get actionFill =>
      dark ? BuddyPalette.darkActionFill : BuddyPalette.action;
  @override
  Color get onActionFill =>
      dark ? BuddyPalette.darkOnAction : BuddyPalette.onAction;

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
  final action = surfaces.actionInk;
  final tokens = AscentTokens(
    canvas: surfaces.canvas,
    surface: surfaces.surface,
    raised: surfaces.elevated,
    recessed: surfaces.groupedFill,
    separator: surfaces.separator,
    label: ink,
    labelSecondary: surfaces.secondaryText,
    labelTertiary: surfaces.tertiaryText,
    action: action,
    actionFill: surfaces.actionFill,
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
            clay: action,
            claySoft: surfaces.neutralSelection,
            slate: action,
            slateSoft: surfaces.neutralSelection,
            ink: ink,
            inkSecondary: surfaces.secondaryText,
            inkMuted: surfaces.tertiaryText,
          )
          as AscentGlass;
  return base.copyWith(
    scaffoldBackgroundColor: surfaces.canvas,
    colorScheme: base.colorScheme.copyWith(
      primary: action,
      onPrimary: surfaces.onActionFill,
      surface: surfaces.surface,
      onSurface: ink,
      outline: surfaces.controlOutline,
      outlineVariant: surfaces.separator,
    ),
    textSelectionTheme: base.textSelectionTheme.copyWith(
      cursorColor: action,
      selectionHandleColor: action,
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
