import 'package:flutter/material.dart';

import '../../../app/theme/home_design.dart';
import '../v7/home_dark_glass.dart';

/// Quiet content surface. Depth is reserved for navigation and overlays.
class HomeOutlineSurface extends StatelessWidget {
  const HomeOutlineSurface({
    super.key,
    required this.child,
    this.surfaceKey,
    this.radius = 24,
    this.padding = const EdgeInsets.all(16),
    this.showOutline = true,
    this.frameless = false,
    this.framed = false,
    this.decoration,
  });

  final Widget child;
  final Key? surfaceKey;
  final double radius;
  final EdgeInsetsGeometry padding;
  final bool showOutline;
  final bool frameless;
  final bool framed;
  final BoxDecoration? decoration;

  @override
  Widget build(BuildContext context) {
    if (frameless) {
      return Padding(key: surfaceKey, padding: padding, child: child);
    }
    if (decoration == null &&
        Theme.of(context).brightness == Brightness.dark) {
      return HomeDarkGlassCard(
        key: surfaceKey,
        radius: radius,
        padding: padding,
        child: child,
      );
    }
    return Container(
      key: surfaceKey,
      padding: padding,
      decoration:
          decoration ??
          (framed
              ? HomeSurfaceStyle.frame(context, radius: radius)
              : HomeSurfaceStyle.decoration(
                  context,
                  outlined: showOutline,
                )),
      child: child,
    );
  }
}

/// Selective materials for the working area, creative space and wellbeing.
abstract final class HomeSurfaceStyle {
  static Color line(BuildContext context) => MediaQuery.highContrastOf(context)
      ? HomeDesign.of(context).controlOutline
      : HomeDesign.of(context).separator;

  static BoxDecoration frame(BuildContext context, {double radius = 18}) =>
      BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: line(context)),
      );

  static BoxDecoration work(BuildContext context) {
    final design = HomeDesign.of(context);
    return BoxDecoration(
      color: design.canvas,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        color: MediaQuery.highContrastOf(context)
            ? design.controlOutline
            : design.workEdge.withValues(alpha: .65),
      ),
    );
  }

  static BoxDecoration mind(BuildContext context) {
    return const BoxDecoration();
  }

  static BoxDecoration wellness(BuildContext context) {
    final design = HomeDesign.of(context);
    return BoxDecoration(
      color: design.canvas,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(
        color: MediaQuery.highContrastOf(context)
            ? design.controlOutline
            : design.wellnessEdge.withValues(alpha: .65),
      ),
    );
  }

  static BoxDecoration decoration(
    BuildContext context, {
    double radius = 0,
    bool outlined = true,
    bool transparent = false,
  }) {
    final colors = HomeDesign.of(context);
    return BoxDecoration(
      color: Colors.transparent,
      border: outlined
          ? Border(
              bottom: BorderSide(
                color: MediaQuery.highContrastOf(context)
                    ? colors.controlOutline
                    : Color.lerp(colors.separator, colors.secondaryText, .16)!,
                width: 1,
              ),
            )
          : null,
    );
  }
}

