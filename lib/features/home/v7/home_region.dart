import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../shared/widgets/ascent_icon.dart';
import 'home_airy.dart';

/// A Home section: a clean white card (graphite at night) with round
/// corners and a soft shadow, floating on the page with room around it.
class HomeRegion extends StatelessWidget {
  const HomeRegion({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 24),
    this.soft = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  /// A whisper of blue inside, for the one thing that should stand out.
  final bool soft;

  /// Corner radius of every Home section.
  static const radius = 24.0;

  /// A section's own fill, for fades that blend a scrolling list into it.
  static Color solid(BuildContext context) => context.tokens.surface;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: soft
              ? Color.alphaBlend(t.action.withValues(alpha: .045), t.surface)
              : t.surface,
          borderRadius: BorderRadius.circular(radius),
          border: dark ? Border.all(color: t.separator) : null,
          boxShadow: dark
              ? null
              : const [
                  BoxShadow(
                    color: CalmBluePalette.cardShadow,
                    blurRadius: 22,
                    spreadRadius: -6,
                    offset: Offset(0, 8),
                  ),
                ],
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A section's header row: a small 3D tile, the title, a quiet count and
/// an optional small action.
class HomeRegionHeader extends StatelessWidget {
  const HomeRegionHeader({
    super.key,
    required this.glyph,
    required this.title,
    this.tint,
    this.count,
    this.trailing,
  });

  final AscentGlyph glyph;
  final String title;

  /// The feature colour; action blue when null.
  final Color? tint;
  final String? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      header: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 34),
        child: Row(
          children: [
            AppIcon3D(glyph: glyph, color: tint ?? t.action, size: 34),
            const SizedBox(width: 12),
            // Title first; the count gives way when space is short.
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: title),
                    if (count != null)
                      TextSpan(
                        text: '  $count',
                        style: AscentTextStyles.meta.copyWith(
                          color: t.labelTertiary,
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AscentTextStyles.section.copyWith(color: t.label),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
