import 'package:flutter/material.dart';

import '../../../app/app_navigation.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import 'home_header_feed.dart';

/// Compact parallel Stats window shown ONLY once all live notifications/cards
/// are cleared or there are none right now.
class EmptyStatsWindow extends StatelessWidget {
  const EmptyStatsWindow({
    super.key,
    required this.rimColor,
    required this.hasThings,
    required this.thingsDone,
    required this.thingsTotal,
    required this.hasCare,
    required this.waterMl,
    required this.waterGoal,
    required this.hasFocus,
    required this.focusMinutes,
    required this.hasMoney,
    required this.spentToday,
    required this.canRestore,
    required this.onRestore,
  });

  final Color rimColor;
  final bool hasThings;
  final int thingsDone;
  final int thingsTotal;
  final bool hasCare;
  final int waterMl;
  final int waterGoal;
  final bool hasFocus;
  final int focusMinutes;
  final bool hasMoney;
  final double spentToday;
  final bool canRestore;
  final VoidCallback onRestore;

  String _compactLiters(int ml) {
    if (ml <= 0) return '0L';
    final l = ml / 1000;
    return l == l.roundToDouble()
        ? '${l.round()}L'
        : '${l.toStringAsFixed(1)}L';
  }

  String _compactRupees(double v) {
    if (v <= 0) return '₹0';
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(1)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}k';
    return '₹${v.round()}';
  }

  @override
  Widget build(BuildContext context) {
    final cells = <({String label, String value, String route, Color color})>[
      if (hasThings)
        (
          label: 'Tasks',
          value: thingsTotal == 0 ? '0' : '$thingsDone/$thingsTotal',
          route: AscentTabs.things,
          color: CalmBluePalette.glassHeaderInk,
        ),
      if (hasCare)
        (
          label: 'Water',
          value: '${_compactLiters(waterMl)}/${_compactLiters(waterGoal)}',
          route: '/hydration',
          color: CalmBluePalette.glassStatusLive,
        ),
      if (hasFocus)
        (
          label: 'Focus',
          value: '${focusMinutes}m',
          route: '/focus',
          color: CalmBluePalette.glassStatusMind,
        ),
      if (hasMoney)
        (
          label: 'Today',
          value: _compactRupees(spentToday),
          route: '/money',
          color: CalmBluePalette.glassHeaderInk,
        ),
    ];

    return Container(
      key: const ValueKey('home_header_empty_state'),
      decoration: BoxDecoration(
        color: CalmBluePalette.glassHeaderPanelFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: rimColor.withValues(alpha: 0.65), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 7),
            child: Row(
              children: [
                Icon(
                  AppIcons.checkCircleOutline,
                  size: 13.5,
                  color: CalmBluePalette.glassStatusReady,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'ALL CAUGHT UP',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AscentTextStyles.eyebrow.copyWith(
                      color: CalmBluePalette.glassHeaderInkMuted,
                      fontSize: 10,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
                if (canRestore)
                  InkWell(
                    key: const ValueKey('home_header_restore'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: onRestore,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        'Show updates',
                        style: AscentTextStyles.meta.copyWith(
                          color: CalmBluePalette.glassStatusLive,
                          fontSize: 10.8,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (cells.isNotEmpty) ...[
            Container(
              height: 1,
              color: CalmBluePalette.glassHeaderRimDark.withValues(alpha: 0.65),
            ),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, cell) in cells.indexed) ...[
                    if (i > 0)
                      Container(
                        width: 1,
                        color: CalmBluePalette.glassHeaderRimDark.withValues(
                          alpha: 0.75,
                        ),
                      ),
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          AscentHaptics.selectionClick();
                          context.open(cell.route);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 9,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                cell.value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    AscentTextStyles.tabular(
                                      AscentTextStyles.meta,
                                    ).copyWith(
                                      color: cell.color,
                                      fontSize: 13.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                              const SizedBox(height: 1.5),
                              Text(
                                cell.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.meta.copyWith(
                                  color: CalmBluePalette.glassHeaderInkSoft,
                                  fontSize: 10.2,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class CategoryFilterStrip extends StatelessWidget {
  const CategoryFilterStrip({
    super.key,
    required this.tabs,
    required this.selected,
    required this.feed,
    required this.rimColor,
    required this.onSelect,
  });

  final List<HeaderFeedCategory> tabs;
  final HeaderFeedCategory selected;
  final HomeHeaderFeed feed;
  final Color rimColor;
  final ValueChanged<HeaderFeedCategory> onSelect;

  @override
  Widget build(BuildContext context) {
    final ink = CalmBluePalette.glassHeaderInk;
    final soft = CalmBluePalette.glassHeaderInkSoft;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          for (final (i, tab) in tabs.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            Builder(
              builder: (_) {
                final active = tab == selected;
                final dotColor = switch (tab) {
                  HeaderFeedCategory.urgent =>
                    CalmBluePalette.glassStatusUrgent,
                  HeaderFeedCategory.live => CalmBluePalette.glassStatusLive,
                  HeaderFeedCategory.money when feed.moneyHasAction =>
                    CalmBluePalette.glassStatusPending,
                  _ => null,
                };
                final count = tab == HeaderFeedCategory.urgent
                    ? feed.urgent.length
                    : null;
                return InkWell(
                  key: ValueKey('home_header_filter_${tab.name}'),
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => onSelect(tab),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: active
                          ? CalmBluePalette.glassHeaderTileActive
                          : CalmBluePalette.glassHeaderTileIdle,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: active
                            ? (dotColor ?? rimColor).withValues(alpha: 0.72)
                            : rimColor.withValues(alpha: 0.38),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (dotColor != null) ...[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: dotColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                        ],
                        Text(
                          count != null ? '${tab.label} · $count' : tab.label,
                          maxLines: 1,
                          style: AscentTextStyles.meta.copyWith(
                            color: active ? ink : soft,
                            fontSize: 11.4,
                            fontWeight: active
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
