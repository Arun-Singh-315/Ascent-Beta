import 'package:flutter/material.dart';

import '../../app/theme/ascent_tokens.dart';
import '../../app/theme/dimension_tokens.dart';
import '../../app/theme/surface_tokens.dart';
import '../../app/theme/text_styles.dart';
import '../../core/services/haptics.dart';
import '../icons/app_icons.dart';
import 'ascent_button.dart';
import 'ascent_card.dart';

/// The top of a screen that holds a lot: at most three numbers and the one
/// thing that needs doing, if anything does.
class CalmSummary extends StatelessWidget {
  const CalmSummary({
    super.key,
    this.numbers = const [],
    this.sentence,
    this.actionKey,
    this.actionLabel,
    this.onAction,
  });

  /// (value, what it counts), at most three.
  final List<(String, String)> numbers;

  /// Said in words instead of [numbers] ("You take 3 medicines. Nothing
  /// is running low.").
  final String? sentence;
  final Key? actionKey;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    assert(numbers.length <= 3);
    final t = context.tokens;
    return AscentCard.solid(
      padding: const EdgeInsets.all(AppSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sentence != null)
            Text(
              sentence!,
              style: AscentTextStyles.row.copyWith(color: t.label),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (value, label) in numbers)
                  Expanded(
                    child: Semantics(
                      label: '$label: $value',
                      excludeSemantics: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              value,
                              maxLines: 1,
                              style: AscentTextStyles.tabular(
                                AscentTextStyles.bigNumber,
                              ).copyWith(color: t.label),
                            ),
                          ),
                          Text(
                            label,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.labelSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          if (actionLabel != null) ...[
            const SizedBox(height: AppSpace.s12),
            AscentButton.primary(
              key: actionKey,
              label: actionLabel!,
              expanded: true,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

/// One group of a [CalmGroups] list.
class CalmGroup {
  const CalmGroup({
    required this.id,
    required this.title,
    required this.count,
    required this.row,
    this.trailing,
    this.folded = false,
  });

  /// Keeps it open or folded while its contents change.
  final String id;
  final String title;
  final int count;

  /// Builds row [i]; only called for rows near the screen.
  final Widget Function(BuildContext context, int i) row;

  /// A quiet value beside the title, e.g. what a day cost.
  final String? trailing;

  /// Starts folded.
  final bool folded;
}

/// Many items without crowding: each group is a header that folds it and a
/// rounded card of rows, five at first and the rest behind "+12 more". A
/// sliver, and lazy: hundreds of rows cost only what is on screen.
class CalmGroups extends StatefulWidget {
  const CalmGroups({super.key, required this.groups, this.limit = 5});
  final List<CalmGroup> groups;
  final int limit;

  @override
  State<CalmGroups> createState() => _CalmGroupsState();
}

class _CalmGroupsState extends State<CalmGroups> {
  final _open = <String, bool>{};
  final _all = <String>{};

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [for (final g in widget.groups) ..._group(context, g)],
  );

  List<Widget> _group(BuildContext context, CalmGroup g) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final open = _open[g.id] ?? !g.folded;
    // One row over the limit is shown, not hidden behind "+1 more".
    final all = _all.contains(g.id) || g.count <= widget.limit + 1;
    final shown = all ? g.count : widget.limit;
    final rows = shown + (all ? 0 : 1);
    const radius = Radius.circular(AscentDimensions.radiusLg);
    final cardBorder = dark ? t.line : t.line.withValues(alpha: 0.9);
    final cardShadow = dark
        ? null
        : [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 2),
            ),
          ];
    final hasOpenRows = open && g.count > 0;
    return [
      // Header ALWAYS lives inside a crisp card boundary — never floating raw
      // on the page canvas!
      SliverToBoxAdapter(
        child: Container(
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: hasOpenRows ? null : const BorderRadius.all(radius),
            border: hasOpenRows
                ? Border(
                    top: BorderSide(color: cardBorder),
                    left: BorderSide(color: cardBorder),
                    right: BorderSide(color: cardBorder),
                    bottom: BorderSide(
                      color: t.separator.withValues(alpha: 0.7),
                    ),
                  )
                : Border.all(color: cardBorder),
            boxShadow: hasOpenRows ? null : cardShadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: Semantics(
              header: true,
              button: true,
              expanded: open,
              child: InkWell(
                key: ValueKey('group_${g.id}'),
                onTap: () {
                  AscentHaptics.selectionClick();
                  setState(() => _open[g.id] = !open);
                },
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 50),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.s14,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  g.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.label.copyWith(
                                    color: t.label,
                                    fontSize: 14.2,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: t.recessed,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${g.count}',
                                  style: AscentTextStyles.meta.copyWith(
                                    color: t.labelSecondary,
                                    fontSize: 11.2,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (g.trailing != null && g.trailing!.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 140),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                g.trailing!,
                                maxLines: 1,
                                textAlign: TextAlign.end,
                                style: AscentTextStyles.tabular(
                                  AscentTextStyles.meta,
                                ).copyWith(
                                  color: t.label,
                                  fontSize: 13.0,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 6),
                        AnimatedRotation(
                          turns: open ? 0.5 : 0.0,
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          child: Icon(
                            AppIcons.expandMore,
                            size: 19,
                            color: t.labelTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      if (hasOpenRows)
        DecoratedSliver(
          decoration: BoxDecoration(
            color: t.surface,
            border: Border(
              left: BorderSide(color: cardBorder),
              right: BorderSide(color: cardBorder),
              bottom: BorderSide(color: cardBorder),
            ),
            boxShadow: cardShadow,
          ),
          sliver: SliverList.builder(
            itemCount: rows,
            itemBuilder: (context, i) => ClipRRect(
              borderRadius: BorderRadius.vertical(
                bottom: i == rows - 1 ? radius : Radius.zero,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (i > 0)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: AppSpace.s14,
                        color: t.separator.withValues(alpha: .7),
                      ),
                    i < shown
                        ? g.row(context, i)
                        : InkWell(
                            key: ValueKey('group_more_${g.id}'),
                            onTap: () => setState(() => _all.add(g.id)),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 46),
                              child: Center(
                                child: Text(
                                  '+${g.count - shown} more',
                                  style: AscentTextStyles.label.copyWith(
                                    color: t.action,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ],
                ),
              ),
            ),
          ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 10)),
    ];
  }
}
