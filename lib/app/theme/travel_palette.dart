import 'package:flutter/material.dart';

/// Travel's palette, unified with Ascent's Calm Blue theme (26 Dec 2026).
/// Token names (`leaf`, `honey`, `clay`, `sky`) stay stable for existing
/// Travel widgets while mapping directly onto Calm Blue grouped surfaces.
/// Read with `context.travel`.
@immutable
class TravelPalette {
  const TravelPalette._({
    required this.page,
    required this.wash,
    required this.card,
    required this.line,
    required this.ink,
    required this.soft,
    required this.leaf,
    required this.leafInk,
    required this.leafTint,
    required this.honey,
    required this.honeyTint,
    required this.honeyInk,
    required this.clay,
    required this.clayTint,
    required this.skyTint,
    required this.skyInk,
    required this.river,
    required this.heroTop,
    required this.heroBottom,
    required this.heroEdge,
    required this.heroInk,
    required this.heroMuted,
    required this.heroPill,
  });
  final Color page, wash, card, line, ink, soft;

  /// Filled buttons; text in leaf; its tint.
  final Color leaf, leafInk, leafTint;
  final Color honey, honeyTint, honeyInk;
  final Color clay, clayTint;
  final Color skyTint, skyInk, river;

  /// Architectural navy boarding-pass hero tokens (used on Apple-white canvas).
  final Color heroTop, heroBottom, heroEdge, heroInk, heroMuted, heroPill;

  static const onLeaf = Color(0xFFFFFFFF);
  static const onHoney = Color(0xFF1A2332);

  /// A code to scan is always black on white, in dark mode too.
  static const codeInk = Color(0xFF000000);
  static const codePaper = Color(0xFFFFFFFF);

  /// Text and frosted controls over a photo.
  static const onPhoto = Color(0xFFFFFFFF);
  static const glass = Color(0x2EFFFFFF);
  static const glassEdge = Color(0x59FFFFFF);
  static const photoShade = Color(0xE60C1410);
  static const photoShadeTop = Color(0x660C1410);
  static const photoShadeNone = Color(0x000C1410);

  /// Drawn evening hills, for a trip with no photo of its own.
  static const dusk = [Color(0xFFCDE0F5), Color(0xFFE6EEF9), Color(0xFFF2F5F9)];
  static const hills = [
    Color(0xFF7FA2CF),
    Color(0xFF567EB5),
    Color(0xFF3A66B8),
    Color(0xFF1E3254),
  ];

  // Calm cool-mist canvas (#F4F7FB light / #0A0F17 dark, Travel v4) behind
  // crisp white elevated cards, hairlines, and Harbor Navy boarding-pass heroes.
  static const light = TravelPalette._(
    page: Color(0xFFF4F7FB),
    wash: Color(0xFFEAF0F7),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFE1E7F0),
    ink: Color(0xFF0F1D30),
    soft: Color(0xFF56657C),
    leaf: Color(0xFF13325C),
    leafInk: Color(0xFF13325C),
    leafTint: Color(0xFFEAF0F8),
    honey: Color(0xFFF1F5FB),
    honeyTint: Color(0xFFEAF0F8),
    honeyInk: Color(0xFF13325C),
    clay: Color(0xFFB23A32),
    clayTint: Color(0xFFFBE8E6),
    skyTint: Color(0xFFEAF0F8),
    skyInk: Color(0xFF13325C),
    river: Color(0xFF4F7CC0),
    heroTop: Color(0xFF102440),
    heroBottom: Color(0xFF1B3A63),
    heroEdge: Color(0xFF284D7E),
    heroInk: Color(0xFFFFFFFF),
    heroMuted: Color(0xFFC8D7EA),
    heroPill: Color(0x24FFFFFF),
  );
  static const dark = TravelPalette._(
    page: Color(0xFF0A0F17),
    wash: Color(0xFF151D28),
    card: Color(0xFF131A24),
    line: Color(0xFF232D3C),
    ink: Color(0xFFE6ECF5),
    soft: Color(0xFF8C9BB0),
    leaf: Color(0xFF3A66B8),
    leafInk: Color(0xFFA9C3E8),
    leafTint: Color(0xFF18263C),
    honey: Color(0xFF1A2230),
    honeyTint: Color(0xFF18263C),
    honeyInk: Color(0xFFA9C3E8),
    clay: Color(0xFFF08A80),
    clayTint: Color(0xFF3A1D1C),
    skyTint: Color(0xFF18263C),
    skyInk: Color(0xFFA9C3E8),
    river: Color(0xFF6A94D6),
    heroTop: Color(0xFF142136),
    heroBottom: Color(0xFF1C2F4C),
    heroEdge: Color(0xFF2B4163),
    heroInk: Color(0xFFF3F6FB),
    heroMuted: Color(0xFFB5C6DE),
    heroPill: Color(0x1FFFFFFF),
  );
}

extension TravelPaletteContext on BuildContext {
  TravelPalette get travel => Theme.of(this).brightness == Brightness.dark
      ? TravelPalette.dark
      : TravelPalette.light;
}
