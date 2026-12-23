import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import 'calm_blue_palette.dart';

/// The colour of the one hero card on a page. White text and the tinted
/// whites on it stay at 4.5:1 or better on every stop (checked in
/// `test/design_lab_test.dart`). [edge] is the thin line around it.
enum HeroTone {
  steel('Steel', [
    CalmBluePalette.homeTopTop,
    CalmBluePalette.homeTopBottom,
  ], CalmBluePalette.homeTopEdge),
  midnight('Midnight', [
    Color(0xFF243B5E),
    Color(0xFF111E34),
  ], Color(0xFF33507C)),
  sea('Sea', [Color(0xFF1C6273), Color(0xFF113C49)], Color(0xFF2C7B8E)),
  forest('Forest', [Color(0xFF2A6150), Color(0xFF173B31)], Color(0xFF3A7A66)),
  graphite('Graphite', [
    Color(0xFF414B59),
    Color(0xFF242B36),
  ], Color(0xFF576375));

  const HeroTone(this.label, this.colors, this.edge);
  final String label;
  final List<Color> colors;
  final Color edge;
}

/// How Ascent's cards are drawn: one set of numbers behind every Home
/// card and the hero card. [standard] is the look Arun picked on his phone
/// (15 Dec 2026). Design Lab tries other numbers live.
class LookRecipe {
  const LookRecipe({
    this.radius = 22,
    this.edge = .7,
    this.shadow = .8,
    this.hero = HeroTone.steel,
  });

  /// Corner radius of every card, 12–32.
  final double radius;

  /// How strong the card's thin border is: 0 none, 1 the full line.
  final double edge;

  /// How far cards lift off the page: 0 flat, 1 the deepest.
  final double shadow;
  final HeroTone hero;

  static const standard = LookRecipe();

  /// Ready-made looks to start from.
  static const presets = {
    'Standard': standard,
    'Before V2': LookRecipe(radius: 24, edge: 1, shadow: .3),
    'Floating': LookRecipe(
      radius: 28,
      edge: 0,
      shadow: 1,
      hero: HeroTone.midnight,
    ),
    'Crisp': LookRecipe(
      radius: 16,
      edge: 1,
      shadow: 0,
      hero: HeroTone.graphite,
    ),
  };

  LookRecipe copyWith({
    double? radius,
    double? edge,
    double? shadow,
    HeroTone? hero,
  }) => LookRecipe(
    radius: radius ?? this.radius,
    edge: edge ?? this.edge,
    shadow: shadow ?? this.shadow,
    hero: hero ?? this.hero,
  );

  /// A white card by day, graphite at night (no shadow there), each shading
  /// softly from top to bottom.
  BoxDecoration card({required bool dark}) => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: dark
          ? const [CalmBluePalette.darkCardTop, CalmBluePalette.darkCardBottom]
          : const [CalmBluePalette.cardTop, CalmBluePalette.cardShade],
    ),
    borderRadius: BorderRadius.circular(radius),
    border: _border(
      dark ? CalmBluePalette.darkCardEdge : CalmBluePalette.homeCardEdge,
    ),
    boxShadow: dark ? null : _lift,
  );

  /// Full-width bottom-rounded obsidian Home header (23 Dec 2026).
  /// Extends edge-to-edge behind the status bar; rounded 28 px at the bottom.
  BoxDecoration headerSurface({required bool dark}) => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: dark
          ? const [
              CalmBluePalette.headerObsidianDarkTop,
              CalmBluePalette.headerObsidianDarkBottom,
            ]
          : const [
              CalmBluePalette.headerObsidianLightTop,
              CalmBluePalette.headerObsidianLightBottom,
            ],
    ),
    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
    border: dark
        ? const Border(
            bottom: BorderSide(color: CalmBluePalette.headerObsidianEdge),
          )
        : null,
  );

  /// Home's top card: the same calm card, a shade deeper towards its foot
  /// and with a clearer edge, so it leads the page without colour.
  BoxDecoration leadCard({required bool dark}) => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: dark
          ? const [
              CalmBluePalette.darkLeadCardTop,
              CalmBluePalette.darkCardBottom,
            ]
          : const [CalmBluePalette.cardTop, CalmBluePalette.leadCardShade],
    ),
    borderRadius: BorderRadius.circular(radius + 4),
    border: Border.all(
      color: dark
          ? CalmBluePalette.darkLeadCardEdge
          : CalmBluePalette.leadCardEdge,
    ),
    boxShadow: dark ? null : _lift,
  );

  /// The one coloured card. At night every tone is the same deep blue.
  BoxDecoration heroCard({required bool dark}) => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? const [
              CalmBluePalette.homeTopNightTop,
              CalmBluePalette.homeTopNightBottom,
            ]
          : hero.colors,
    ),
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: dark ? CalmBluePalette.homeTopNightEdge : hero.edge,
    ),
    boxShadow: dark ? null : _lift,
  );

  Border? _border(Color c) =>
      edge <= 0 ? null : Border.all(color: c.withValues(alpha: c.a * edge));

  /// Two soft layers: a close one that grounds the card, a wide one that
  /// lifts it.
  List<BoxShadow>? get _lift => shadow <= 0
      ? null
      : [
          BoxShadow(
            color: CalmBluePalette.label.withValues(alpha: .07 * shadow),
            blurRadius: 3,
            offset: const Offset(0, 1),
          ),
          BoxShadow(
            color: CalmBluePalette.label.withValues(alpha: .13 * shadow),
            blurRadius: 12 + 16 * shadow,
            spreadRadius: -4,
            offset: Offset(0, 3 + 7 * shadow),
          ),
        ];

  Map<String, Object> toJson() => {
    'radius': radius,
    'edge': edge,
    'shadow': shadow,
    'hero': hero.name,
  };

  /// Unknown or out-of-range values fall back to [standard].
  factory LookRecipe.fromJson(Map<String, dynamic> json) {
    double number(String key, double fallback, double min, double max) {
      final v = json[key];
      return v is num && v >= min && v <= max ? v.toDouble() : fallback;
    }

    return LookRecipe(
      radius: number('radius', standard.radius, 12, 32),
      edge: number('edge', standard.edge, 0, 1),
      shadow: number('shadow', standard.shadow, 0, 1),
      hero: HeroTone.values.firstWhere(
        (h) => h.name == json['hero'],
        orElse: () => standard.hero,
      ),
    );
  }

  /// The numbers as Dart, ready to become [standard].
  String toDart() =>
      'LookRecipe(radius: ${radius.round()}, edge: ${edge.toStringAsFixed(1)}, '
      'shadow: ${shadow.toStringAsFixed(1)}, hero: HeroTone.${hero.name})';

  List<Object> get _values => [radius, edge, shadow, hero];

  @override
  bool operator ==(Object other) =>
      other is LookRecipe && listEquals(other._values, _values);

  @override
  int get hashCode => Object.hashAll(_values);
}

/// Hands the [LookRecipe] down the tree. Anywhere without it (tests,
/// previews) draws [LookRecipe.standard].
class LookScope extends InheritedWidget {
  const LookScope({super.key, required this.look, required super.child});

  final LookRecipe look;

  static LookRecipe of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LookScope>()?.look ??
      LookRecipe.standard;

  @override
  bool updateShouldNotify(LookScope old) => old.look != look;
}
