import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/calm_blue_palette.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/day_balance.dart';
import '../../../../core/planning/day_planner_provider.dart';
import '../../../../core/planning/planner_models.dart';
import '../../../../core/services/haptics.dart';
import '../../../../shared/icons/app_icons.dart';
import '../../sheets/weekly_grid_sheet.dart';
import 'day_horizon_bar.dart';
import 'week_load_strip.dart';

/// Current or next upcoming actionable item spotlighted in the Hero Header.
@immutable
class HeroSpotlight {
  const HeroSpotlight({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.isTimed,
    required this.onTap,
    required this.onAction,
  });

  final String eyebrow;
  final String title;
  final String subtitle;
  final String actionLabel;
  final bool isTimed;
  final VoidCallback onTap;
  final VoidCallback onAction;
}

/// Flagship Harbor Navy (light) / Deep Obsidian (dark) hero header:
/// - Clean single top bar (no noisy circle clusters)
/// - Live **Now / Next Up** spotlight with 1-tap Start / Done action
/// - Slim proportional `DayHorizonBar` with live `Now` pin (no duplicate legends)
/// - Optional expandable 7-day `WeekLoadStrip` sparkline
class PlannerHeroHeader extends StatelessWidget {
  const PlannerHeroHeader({
    super.key,
    required this.selectedDay,
    required this.now,
    required this.prefs,
    required this.balance,
    required this.weekBars,
    required this.showWeek,
    required this.onToggleWeek,
    required this.onPrevDay,
    required this.onNextDay,
    required this.onSelectDay,
    required this.onOpenShapeDay,
    required this.onOpenMore,
    required this.onBack,
    this.spotlight,
    this.onTapSlice,
  });

  final DateTime selectedDay;
  final DateTime now;
  final PlannerPrefs prefs;
  final DayBalanceSummary balance;
  final List<WeekDayLoadBar> weekBars;
  final bool showWeek;
  final ValueChanged<bool> onToggleWeek;
  final VoidCallback onPrevDay;
  final VoidCallback onNextDay;
  final ValueChanged<DateTime> onSelectDay;
  final VoidCallback onOpenShapeDay;
  final VoidCallback onOpenMore;
  final VoidCallback onBack;
  final HeroSpotlight? spotlight;
  final ValueChanged<HorizonSlice>? onTapSlice;

  String _dayHeadline(DateTime d) {
    final today = DateTime(now.year, now.month, now.day);
    final norm = DateTime(d.year, d.month, d.day);
    final diff = norm.difference(today).inDays;
    final datePart = DateFormat('EEE, d MMM').format(d);
    return switch (diff) {
      0 => datePart,
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      _ => datePart,
    };
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final topPadding = MediaQuery.paddingOf(context).top;
    final isToday =
        selectedDay.year == now.year &&
        selectedDay.month == now.month &&
        selectedDay.day == now.day;

    final statusColor = switch (balance.loadState) {
      DayLoadState.overloaded => CalmBluePalette.glassStatusUrgent,
      DayLoadState.busy => CalmBluePalette.glassStatusPending,
      DayLoadState.balanced => CalmBluePalette.glassStatusReady,
      DayLoadState.light => CalmBluePalette.glassStatusLive,
    };

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [
                  CalmBluePalette.darkSummaryTop,
                  CalmBluePalette.darkSummaryBottom,
                ]
              : const [
                  CalmBluePalette.summaryTop,
                  CalmBluePalette.summaryBottom,
                ],
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
        boxShadow: [
          BoxShadow(
            color: CalmBluePalette.summaryShadow.withValues(alpha: 0.24),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, topPadding + 4, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Single clean top bar: Back · Day Pager · Day/Wk · Shape · More
            Row(
              children: [
                _QuietIconBtn(
                  key: const ValueKey('planner_back'),
                  icon: AppIcons.chevronLeft,
                  tooltip: 'Back',
                  onTap: onBack,
                ),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          AscentHaptics.selectionClick();
                          onPrevDay();
                        },
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(
                            AppIcons.chevronLeft,
                            size: 16,
                            color: CalmBluePalette.summaryMuted,
                          ),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          _dayHeadline(selectedDay),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AscentTextStyles.label.copyWith(
                            color: CalmBluePalette.summaryInk,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          AscentHaptics.selectionClick();
                          onNextDay();
                        },
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(
                            AppIcons.chevronRight,
                            size: 16,
                            color: CalmBluePalette.summaryMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.2,
                  child: _DayWeekToggle(
                    showWeek: showWeek,
                    onChanged: onToggleWeek,
                  ),
                ),
                _QuietIconBtn(
                  key: const ValueKey('planner_shape_day'),
                  icon: AppIcons.tune,
                  tooltip: 'Shape your day',
                  onTap: onOpenShapeDay,
                ),
                _QuietIconBtn(
                  key: const ValueKey('planner_more_menu'),
                  icon: AppIcons.moreHoriz,
                  tooltip: 'More options',
                  onTap: onOpenMore,
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Live Next-Up / Now Spotlight (instant clarity in 0.5 seconds!)
            if (spotlight != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: spotlight!.onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      color: statusColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      '${spotlight!.eyebrow} · ${balance.loadState.label.toUpperCase()}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AscentTextStyles.eyebrow.copyWith(
                                        color: CalmBluePalette.summaryMuted,
                                        fontSize: 10.5,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                spotlight!.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.section.copyWith(
                                  color: CalmBluePalette.summaryInk,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                spotlight!.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AscentTextStyles.caption.copyWith(
                                  color: CalmBluePalette.summarySoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: () {
                            AscentHaptics.lightImpact();
                            spotlight!.onAction();
                          },
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 40),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: CalmBluePalette.glassHeaderTileActive,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: CalmBluePalette.glassHeaderRimLight,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  spotlight!.isTimed
                                      ? AppIcons.playArrow
                                      : AppIcons.check,
                                  size: 16,
                                  color: CalmBluePalette.summaryInk,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  spotlight!.actionLabel,
                                  style: AscentTextStyles.caption.copyWith(
                                    color: CalmBluePalette.summaryInk,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${prefs.dayStyle.label.toUpperCase()} · ${balance.loadState.label.toUpperCase()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.eyebrow.copyWith(
                              color: CalmBluePalette.summaryMuted,
                              fontSize: 10.5,
                              letterSpacing: 0.7,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            isToday
                                ? 'Clear runway ahead'
                                : '${formatDurationCompact(balance.freeMinutes)} open to shape',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.section.copyWith(
                              color: CalmBluePalette.summaryInk,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${formatDurationCompact(balance.bookedMinutes)} booked',
                      style: AscentTextStyles.tabular(AscentTextStyles.caption)
                          .copyWith(
                            color: statusColor,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),

            const SizedBox(height: 10),

            // Slim glowing horizon bar (zero duplicate legends!)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showWeek) ...[
                    WeekLoadStrip(
                      bars: weekBars,
                      selectedDay: selectedDay,
                      onSelectDay: onSelectDay,
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: InkWell(
                        key: const ValueKey('planner_expand_week_btn'),
                        borderRadius: BorderRadius.circular(999),
                        onTap: () {
                          AscentHaptics.selectionClick();
                          showWeeklyGridSheet(
                            context,
                            bars: weekBars,
                            selectedDay: selectedDay,
                            onSelectDay: onSelectDay,
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Expand week',
                                style: AscentTextStyles.caption.copyWith(
                                  color: CalmBluePalette.summaryMuted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 2),
                              const Icon(
                                AppIcons.chevronRight,
                                size: 14,
                                color: CalmBluePalette.summaryMuted,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                  DayHorizonBar(
                    balance: balance,
                    now: now,
                    isToday: isToday,
                    onDarkHero: true,
                    compact: true,
                    onTapSlice: onTapSlice,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuietIconBtn extends StatelessWidget {
  const _QuietIconBtn({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    child: InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () {
        AscentHaptics.selectionClick();
        onTap();
      },
      child: SizedBox(
        width: 40,
        height: 40,
        child: Icon(icon, size: 20, color: CalmBluePalette.summaryInk),
      ),
    ),
  );
}

class _DayWeekToggle extends StatelessWidget {
  const _DayWeekToggle({required this.showWeek, required this.onChanged});
  final bool showWeek;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: CalmBluePalette.summaryTrack,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TogglePill(
          label: 'D',
          active: !showWeek,
          onTap: () => onChanged(false),
        ),
        _TogglePill(label: 'W', active: showWeek, onTap: () => onChanged(true)),
      ],
    ),
  );
}

class _TogglePill extends StatelessWidget {
  const _TogglePill({
    required this.label,
    required this.active,
    required this.onTap,
  });
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(999),
    onTap: () {
      AscentHaptics.selectionClick();
      onTap();
    },
    child: Container(
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: active
            ? CalmBluePalette.glassHeaderTileActive
            : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: AscentTextStyles.caption.copyWith(
          fontSize: 11,
          color: active
              ? CalmBluePalette.summaryInk
              : CalmBluePalette.summaryMuted,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    ),
  );
}
