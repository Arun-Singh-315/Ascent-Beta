import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../shared/widgets/ascent_icon.dart';

/// A Home v7 section: a soft surface (barely-there fill, 1 pt edge, 24 pt
/// corners, no shadow) so the page reads as one calm sheet with clear
/// parts, never floating content and never heavy cards.
class HomeRegion extends StatelessWidget {
  const HomeRegion({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 22),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  /// Corner radius of every Home section: round and soft.
  static const radius = 28.0;

  /// The section's colour as seen on the page (its soft fill over the
  /// canvas), for fades that blend a scrolling list into the section.
  static Color solid(BuildContext context) {
    final t = context.tokens;
    return Color.alphaBlend(t.region, t.canvas);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // A 1.2 pt ocean edge (sky into sea) around the soft fill.
    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [t.oceanTop, t.oceanBottom],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(1.2),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: solid(context),
              borderRadius: BorderRadius.circular(radius - 1.2),
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      ),
    );
  }
}

/// A section's header row: tinted glyph tile, title, quiet count and an
/// optional small action.
class HomeRegionHeader extends StatelessWidget {
  const HomeRegionHeader({
    super.key,
    required this.glyph,
    required this.title,
    this.tint,
    this.count,
    this.trailing,
    this.subtitle,
  });

  final AscentGlyph glyph;
  final String title;

  /// One quiet line saying what the section is for, for new users.
  final String? subtitle;

  /// The feature colour; navy (action) when null.
  final Color? tint;
  final String? count;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final c = tint ?? t.action;
    final row = Semantics(
      header: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 28),
        child: Row(
          children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: AscentIcon(glyph, size: 16, color: c),
            ),
            const SizedBox(width: 8),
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
                style: AscentTextStyles.section.copyWith(color: t.action),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
    if (subtitle == null) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        Padding(
          padding: const EdgeInsets.only(left: 34, top: 2),
          child: Text(
            subtitle!,
            style: AscentTextStyles.meta.copyWith(color: t.labelSecondary),
          ),
        ),
      ],
    );
  }
}
