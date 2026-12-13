import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/appearance_provider.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../shared/widgets/ascent_backdrop.dart';
import '../../../shared/widgets/ascent_icon.dart';
import 'home_airy.dart';

/// Home's one card (the user's call, Dec 2026): the top card, a deeper
/// mint than the ice mint page by day (graphite at night), with a clear
/// 1 px border so its edge reads at a glance. Every other section sits open
/// on the page.
BoxDecoration homeCardDecoration(BuildContext context) {
  final t = context.tokens;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? const [CalmBluePalette.darkCardTop, CalmBluePalette.darkCardBottom]
          : const [CalmBluePalette.mintCardTop, CalmBluePalette.mintCardBottom],
    ),
    borderRadius: BorderRadius.circular(HomeRegion.radius),
    border: Border.all(
      color: dark ? t.separator : CalmBluePalette.mintCardEdge,
    ),
    boxShadow: dark
        ? null
        : const [
            BoxShadow(
              color: CalmBluePalette.cardShadow,
              blurRadius: 12,
              spreadRadius: -8,
              offset: Offset(0, 4),
            ),
          ],
  );
}

/// A Home section, open on the page (no box of its own: only the top card
/// is boxed), with room around it.
///
/// The gap below follows the person's Home density unless the caller sets
/// it.
class HomeRegion extends ConsumerWidget {
  const HomeRegion({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.soft = false,
    this.tight = false,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;

  /// A smaller gap below, for cards that stack as one group.
  final bool tight;

  /// Kept for callers; sections are open now, so it changes nothing.
  final bool soft;

  /// Corner radius of every Home section.
  static const radius = 24.0;

  /// A section's own fill, for fades that blend a scrolling list into it.
  static Color solid(BuildContext context) =>
      AscentBackdrop.bottomOf(context, BackdropTone.homeMint);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = ref.watch(appearanceProvider.select((a) => a.density));
    return Padding(
      padding:
          margin ??
          EdgeInsets.fromLTRB(
            16,
            0,
            16,
            tight ? (density.gap * 2 / 3).roundToDouble() : density.gap,
          ),
      // Open on the page: the content lines up with the header above.
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: child,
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
