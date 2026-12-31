import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/calm_blue_palette.dart';
import '../../app/theme/text_styles.dart';
import 'ascent_card.dart';

/// The inset grouped list (docs/DESIGN_SYSTEM.md §3.3): many rows in one rounded card,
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

  /// A name's initial on a soft circle of a colour picked from the name,
  /// so the same payee always looks the same and rows are easy to tell
  /// apart.
  static Widget monogram(
    BuildContext context,
    String name, {
    double size = 36,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const light = [
      CalmBluePalette.catFood,
      CalmBluePalette.catGroceries,
      CalmBluePalette.catShopping,
      CalmBluePalette.catTransport,
      CalmBluePalette.catTravel,
      CalmBluePalette.catPeople,
      CalmBluePalette.catCare,
      CalmBluePalette.catBills,
    ];
    const night = [
      CalmBluePalette.darkCatFood,
      CalmBluePalette.darkCatGroceries,
      CalmBluePalette.darkCatShopping,
      CalmBluePalette.darkCatTransport,
      CalmBluePalette.darkCatTravel,
      CalmBluePalette.darkCatPeople,
      CalmBluePalette.darkCatCare,
      CalmBluePalette.darkCatBills,
    ];
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final letters = words.isEmpty
        ? '?'
        : (words.length == 1 ? words.first[0] : '${words[0][0]}${words[1][0]}')
              .toUpperCase();
    final i =
        name.toLowerCase().codeUnits.fold<int>(
          0,
          (a, b) => (a * 31 + b) & 0x7fffffff,
        ) %
        light.length;
    final c = (dark ? night : light)[i];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.withValues(alpha: .16),
        shape: BoxShape.circle,
      ),
      child: Text(
        letters,
        style: AscentTextStyles.label.copyWith(
          color: c,
          fontSize: size * .36,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  /// The standard trailing value: a bold amount the eye lands on, with an
  /// optional small caption under it, both right-aligned.
  static Widget value(
    BuildContext context,
    String amount, {
    String? caption,
    Color? color,
    Key? key,
  }) {
    final t = context.tokens;
    return Column(
      key: key,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          amount,
          style: AscentTextStyles.tabular(AscentTextStyles.value).copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -.2,
            color: color ?? t.label,
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: 2),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: AscentTextStyles.meta.copyWith(
                color: t.labelTertiary,
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      ],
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
            padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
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
                          fontWeight: FontWeight.w500,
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
                if (trailing != null) ...[
                  const SizedBox(width: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 150),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: trailing!,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
