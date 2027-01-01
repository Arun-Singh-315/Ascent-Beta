import 'package:flutter/material.dart';

import 'ascent_tokens.dart';
import 'glass_theme.dart';
import 'monochrome_surfaces.dart';

/// Buddy's calm, personal chat palette: pure Apple-white canvas (inspired by
/// clean peer-to-peer payment chats), crisp hairline-bordered white reply &
/// plan cards, and soft calm blue-tinted outgoing user bubbles. Zero loud
/// gradients or rainbow edges.
///
/// Meaning colours (done, due soon, overdue) stay the app's own.
abstract final class BuddyPalette {
  // ── Light (pure Apple-white personal chat) ─────────────────────────────────
  static const canvas = Color(0xFFFFFFFF);
  static const surface = Color(0xFFFFFFFF);
  static const raised = Color(0xFFFFFFFF);
  static const recessed = Color(0xFFF3F6FA);
  static const separator = Color(0xFFE1E7EF);
  static const ink = Color(0xFF1A2332);
  static const inkSecondary = Color(0xFF4A5668);
  static const inkMuted = Color(0xFF6B7788);
  static const action = Color(0xFF1A62D6);
  static const onAction = Color(0xFFFFFFFF);
  static const tint = Color(0xFFEBF2FC);
  static const outline = Color(0xFFC8D3E1);

  /// Clean pure white — zero funky wash behind chat messages.
  static const backdropLight = [
    Color(0xFFFFFFFF),
    Color(0xFFFFFFFF),
    Color(0xFFFFFFFF),
  ];
  static const glowSky = Color(0x00FFFFFF);
  static const glowMint = Color(0x00FFFFFF);
  static const glowPeach = Color(0x00FFFFFF);

  /// Calm single hairline edge (kept as list for compatibility with AscentComposer).
  static const mark = [Color(0xFFD5DEE9), Color(0xFFD5DEE9)];

  /// Buddy's round mark: clean calm slate blue.
  static const markFill = Color(0xFF2F68C8);

  // ── Dark ───────────────────────────────────────────────────────────────────
  static const darkCanvas = Color(0xFF0E1116);
  static const darkSurface = Color(0xFF161B23);
  static const darkRaised = Color(0xFF1C222D);
  static const darkRecessed = Color(0xFF1F2632);
  static const darkSeparator = Color(0xFF2A3240);
  static const darkInk = Color(0xFFE8EDF5);
  static const darkInkSecondary = Color(0xFFAEB9CA);
  static const darkInkMuted = Color(0xFF8C99AD);
  static const darkAction = Color(0xFF8EB1EC);
  static const darkActionFill = Color(0xFF3A66B8);
  static const darkOnAction = Color(0xFFFFFFFF);
  static const darkTint = Color(0xFF1B2B45);
  static const darkOutline = Color(0xFF46556B);

  static const backdropDark = [
    Color(0xFF0E1116),
    Color(0xFF0E1116),
    Color(0xFF0E1116),
  ];
  static const darkGlowSky = Color(0x00000000);
  static const darkGlowMint = Color(0x00000000);
  static const darkGlowPeach = Color(0x00000000);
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
