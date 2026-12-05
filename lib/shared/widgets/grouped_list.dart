import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/text_styles.dart';
import 'ascent_card.dart';

/// The inset grouped list (CLAUDE.md §3.3): many rows in one rounded card,
/// split by hairlines that start after the leading tile. Use it for any
/// list of user data, so a screen shows many items at once instead of one
/// tall card each.
class GroupedList extends StatelessWidget {
  const GroupedList({super.key, required this.rows, this.indent = 64});

  final List<Widget> rows;

  /// Where separators start (after the leading tile).
  final double indent;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AscentCard.solid(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0)
              Divider(
                height: 1,
                thickness: 1,
                indent: indent,
                color: t.separator.withValues(alpha: .7),
              ),
            r,
          ],
        ],
      ),
    );
  }
}

/// One row of a [GroupedList]: a leading tile, a title, one quiet line
/// under it, an optional slim extra (a progress bar) and trailing
/// content (an amount, a small action). Taps open the item's actions.
class GroupedRow extends StatelessWidget {
  const GroupedRow({
    super.key,
    required this.title,
    this.leading,
    this.subtitle,
    this.trailing,
    this.below,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
  });

  final String title;
  final Widget? leading;
  final String? subtitle;
  final Widget? trailing;

  /// A slim extra under the text, e.g. a progress bar.
  final Widget? below;
  final VoidCallback? onTap, onLongPress;
  final String? semanticLabel;

  /// The standard 36 px leading tile with an icon.
  static Widget tile(BuildContext context, IconData icon, {Color? color}) {
    final t = context.tokens;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: color == null ? t.recessed : color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icon, size: 18, color: color ?? t.labelSecondary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Semantics(
      button: onTap != null,
      label: semanticLabel,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 14)],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.row.copyWith(
                          color: t.label,
                          fontSize: 15,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.meta.copyWith(
                            color: t.labelTertiary,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                      if (below != null) ...[const SizedBox(height: 6), below!],
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
