import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/surface_tokens.dart';

/// A pinned bottom bar for a screen's primary CTA so important buttons never
/// hide below the scroll fold (above-the-fold rule).
class AscentPinnedFooter extends StatelessWidget {
  const AscentPinnedFooter({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(
      AppSpace.s16,
      AppSpace.s10,
      AppSpace.s16,
      AppSpace.s12,
    ),
    this.showDivider = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.canvas,
        border: showDivider
            ? Border(top: BorderSide(color: t.separator.withValues(alpha: 0.7)))
            : null,
      ),
      child: SafeArea(
        top: false,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
