import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import 'ascent_icon.dart';

/// The trailing "opens something" mark on a tappable row: a chevron in a
/// small soft circle, so the row reads as a button (docs/PRODUCT.md §0 of the
/// feature script). Decoration only; the row itself handles the tap.
class RowChevron extends StatelessWidget {
  const RowChevron({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return ExcludeSemantics(
      child: Container(
        width: 28,
        height: 28,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: t.actionTint, shape: BoxShape.circle),
        child: AscentIcon(AscentGlyph.chevron, size: 14, color: t.action),
      ),
    );
  }
}
