import 'package:flutter/material.dart';

/// How every scrollable in Ascent feels: the soft iOS bounce at the ends
/// (always scrollable, so short lists still give), with no Android glow
/// or stretch and no scrollbar drawn over content.
///
/// A scroll view that sets its own `physics` (a horizontal chip row that
/// must not scroll, a page view) keeps it.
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
  ) => child;
}
