import 'package:flutter/material.dart';

/// Travel's own colours, used in Travel only (Arun's call, 16 Dec 2026).
/// Four colours, each with one meaning, so no single one takes over:
/// leaf = do it or done, honey = chosen or worth a look, clay = live or not
/// settled, sky = the journey and water. Read with `context.travel`.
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
  });
  final Color page, wash, card, line, ink, soft;

  /// Filled buttons; text in leaf; its tint.
  final Color leaf, leafInk, leafTint;
  final Color honey, honeyTint, honeyInk;
  final Color clay, clayTint;
  final Color skyTint, skyInk, river;

  static const onLeaf = Color(0xFFFFFFFF);
  static const onHoney = Color(0xFF33280C);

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
  static const dusk = [Color(0xFF8FC3D1), Color(0xFFCFE3DA), Color(0xFFFCF1D2)];
  static const hills = [
    Color(0xFF7FAE9A),
    Color(0xFF568873),
    Color(0xFF3F6D5A),
    Color(0xFF2B4D40),
  ];

  static const light = TravelPalette._(
    page: Color(0xFFFFFFFF),
    wash: Color(0xFFF4F7F5),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFE3E9E5),
    ink: Color(0xFF22302A),
    soft: Color(0xFF57655E),
    leaf: Color(0xFF3F6D5A),
    leafInk: Color(0xFF2F5848),
    leafTint: Color(0xFFE6F1EA),
    honey: Color(0xFFF4D27A),
    honeyTint: Color(0xFFFCF1D2),
    honeyInk: Color(0xFF6B4E0C),
    clay: Color(0xFFB5533A),
    clayTint: Color(0xFFFBE8E1),
    skyTint: Color(0xFFE2F0F4),
    skyInk: Color(0xFF235A68),
    river: Color(0xFF8FC3D1),
  );
  static const dark = TravelPalette._(
    page: Color(0xFF131615),
    wash: Color(0xFF1A1F1D),
    card: Color(0xFF1E2422),
    line: Color(0xFF2E3633),
    ink: Color(0xFFECF0EE),
    soft: Color(0xFFA9B4AF),
    leaf: Color(0xFF47765F),
    leafInk: Color(0xFFA5D2BD),
    leafTint: Color(0xFF24352E),
    honey: Color(0xFFDCB860),
    honeyTint: Color(0xFF3A311B),
    honeyInk: Color(0xFFF0D391),
    clay: Color(0xFFF2A489),
    clayTint: Color(0xFF3C251E),
    skyTint: Color(0xFF1D3238),
    skyInk: Color(0xFFA3D3DE),
    river: Color(0xFF3F6E7B),
  );
}

extension TravelPaletteContext on BuildContext {
  TravelPalette get travel => Theme.of(this).brightness == Brightness.dark
      ? TravelPalette.dark
      : TravelPalette.light;
}
