import 'package:flutter/material.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../shared/widgets/ascent_icon.dart';

/// A Home v7 section: a soft surface (barely-there fill, 1 pt edge, 24 pt
/// corners, no shadow) so the page reads as one calm sheet with clear
/// parts, never floating content and never heavy cards.
class HomeRegion extends StatelessWidget {
  const HomeRegion({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.fromLTRB(16, 0, 16, 20),
    this.soft = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  /// A whisper of blue inside, for the one thing that should stand out
  /// (the Now card). Every other section is an outline only.
  final bool soft;

  /// Corner radius of every Home section: round and soft.
  static const radius = 28.0;

  /// The page colour behind a section (sections have no fill), for fades
  /// that blend a scrolling list into it.
  static Color solid(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? CalmBluePalette.backdropDark[1]
      : CalmBluePalette.backdropLight[1];

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: margin,
      child: CustomPaint(
        painter: _OceanOutline(
          top: t.oceanTop,
          bottom: t.oceanBottom,
          fill: soft ? t.action.withValues(alpha: .045) : null,
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A rounded outline drawn with a sky-to-sea gradient, and an optional
/// faint fill. No box, no shadow: the page shows through.
class _OceanOutline extends CustomPainter {
  _OceanOutline({required this.top, required this.bottom, this.fill});
  final Color top, bottom;
  final Color? fill;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(.6),
      const Radius.circular(HomeRegion.radius),
    );
    if (fill != null) canvas.drawRRect(rrect, Paint()..color = fill!);
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_OceanOutline old) =>
      old.top != top || old.bottom != bottom || old.fill != fill;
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
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: c.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: AscentIcon(glyph, size: 19, color: c),
            ),
            const SizedBox(width: 10),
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
        // A short tagline, not a sentence: small capitals in the
        // section's colour.
        Padding(
          padding: const EdgeInsets.only(left: 42, top: 1),
          child: Text(
            subtitle!.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AscentTextStyles.eyebrow.copyWith(
              color: c.withValues(alpha: .85),
              letterSpacing: 1.1,
              fontSize: 10.5,
            ),
          ),
        ),
      ],
    );
  }
}
