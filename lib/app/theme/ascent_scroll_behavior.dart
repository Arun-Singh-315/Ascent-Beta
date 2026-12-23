import 'package:flutter/material.dart';

import 'ascent_tokens.dart';

/// How every scrollable in Ascent feels: the soft iOS bounce at the ends
/// (always scrollable, so short lists still give), with no Android glow
/// or stretch, and a subtle slim 3 px auto-fading side scrollbar on vertical
/// scroll views so users always know when more content lives below.
///
/// Horizontal chip rows stay bar-free. A scroll view that sets its own
/// `physics` keeps it.
class AscentScrollBehavior extends MaterialScrollBehavior {
  const AscentScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(
        decelerationRate: ScrollDecelerationRate.normal,
        parent: AlwaysScrollableScrollPhysics(),
      );

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final isVertical =
        details.direction == AxisDirection.down ||
        details.direction == AxisDirection.up;
    if (!isVertical) return child;
    final t = context.tokens;
    return RawScrollbar(
      controller: details.controller,
      thumbColor: t.labelTertiary.withValues(alpha: 0.36),
      radius: const Radius.circular(99),
      thickness: 3,
      mainAxisMargin: 6,
      crossAxisMargin: 3,
      minThumbLength: 28,
      fadeDuration: const Duration(milliseconds: 300),
      timeToFade: const Duration(milliseconds: 900),
      interactive: false,
      child: child,
    );
  }
}
