import 'package:flutter/widgets.dart';

/// The white shades a person can pick for the page background in Make it
/// yours (Arun's call, 15 Dec 2026). Each is a soft top-to-bottom gradient.
/// Body text (`#1A2332`) stays above 13:1 and hint text (`#5B677C`) above
/// 4.5:1 on every shade's darkest stop; `test/page_shades_test.dart` checks
/// it. Light mode only: dark mode keeps one charcoal canvas.
enum PageShade {
  pearl('Pearl', 'Cool white to soft blue', Color(0xFFFBFCFE), Color(0xFFEAF0F7)),
  linen('Linen', 'Warm cream', Color(0xFFFFFDF9), Color(0xFFF2ECE3)),
  mist('Mist', 'White to soft sage', Color(0xFFF9FCFB), Color(0xFFE6EFEC)),
  dawn('Dawn', 'Peach to sky', Color(0xFFFFF8F2), Color(0xFFE9F0F8)),
  cloud('Cloud', 'Neutral grey', Color(0xFFFBFBFC), Color(0xFFECEDF0));

  const PageShade(this.label, this.feel, this.top, this.bottom);

  final String label;

  /// One line saying what the shade feels like.
  final String feel;
  final Color top;
  final Color bottom;

  List<Color> get colors => [top, bottom];

  /// The 1 px border every card wears on a shaded page, so each area reads
  /// as its own box even on the lightest shade.
  static const cardBorder = Color(0xFFD3DCE6);
}

/// Hands the chosen [PageShade] down the tree. Placed once at the app root;
/// anywhere without it (tests, previews) falls back to [PageShade.pearl].
class PageShadeScope extends InheritedWidget {
  const PageShadeScope({super.key, required this.shade, required super.child});

  final PageShade shade;

  static PageShade of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PageShadeScope>()?.shade ??
      PageShade.pearl;

  @override
  bool updateShouldNotify(PageShadeScope old) => old.shade != shade;
}
