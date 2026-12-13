import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/appearance_provider.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../shared/widgets/ascent_icon.dart';
import 'home_airy.dart';

/// Home's top card (the user's call, Dec 2026): white easing into the
/// palest sky by day (graphite at night), with a soft blue hairline edge
/// and a gentle shadow, so it leads without shouting.
BoxDecoration homeTopCardDecoration(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? const [CalmBluePalette.darkCardTop, CalmBluePalette.darkCardBottom]
          : const [CalmBluePalette.cardTop, CalmBluePalette.homeTopBottom],
    ),
    borderRadius: BorderRadius.circular(HomeRegion.radius),
    border: Border.all(
      color: dark ? CalmBluePalette.darkCardEdge : CalmBluePalette.homeTopEdge,
    ),
    boxShadow: dark ? null : _shadow,
  );
}

/// Every other Home section (the user's call, Dec 2026): a white card by
/// day (graphite at night) with a hairline edge and a soft shadow.
BoxDecoration homeCardDecoration(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return BoxDecoration(
    color: dark ? CalmBluePalette.darkCardBottom : CalmBluePalette.cardTop,
    borderRadius: BorderRadius.circular(HomeRegion.radius),
    border: Border.all(
      color: dark ? CalmBluePalette.darkCardEdge : CalmBluePalette.homeCardEdge,
    ),
    boxShadow: dark ? null : _shadow,
  );
}

const _shadow = [
  BoxShadow(
    color: CalmBluePalette.homeCardShadow,
    blurRadius: 14,
    spreadRadius: -6,
    offset: Offset(0, 4),
  ),
];

/// A Home section: a white bordered card (see [homeCardDecoration]) with
/// room around it.
///
/// Padding and the gap below follow the person's Home density unless the
/// caller sets them.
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

  /// Kept for callers; every section wears the same card.
  final bool soft;

  /// Corner radius of every Home section.
  static const radius = 24.0;

  /// A section's own fill, for fades that blend a scrolling list into it.
  static Color solid(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? CalmBluePalette.darkCardBottom
      : CalmBluePalette.cardTop;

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
      child: DecoratedBox(
        decoration: homeCardDecoration(context),
        child: Padding(
          padding: padding ?? EdgeInsets.all(density.padding),
          child: child,
        ),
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
