import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/calm_blue_palette.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/day_balance.dart';
import '../../../../core/planning/day_planner_provider.dart';
import '../../../../core/planning/planner_models.dart';
import '../../../../core/services/haptics.dart';
import '../../../../shared/icons/app_icons.dart';
import 'day_horizon_bar.dart';
import 'week_load_strip.dart';

/// Edge-to-edge Harbor Navy (light) / Deep Obsidian (dark) hero header for the
/// unified Planning hub. Holds date navigation, `Day | Week` toggle, quick
/// actions (`Shape day`, `Search`, `More`), and the live visual horizon bar
/// + interactive 7-day load sparkline.
class PlannerHeroHeader extends StatelessWidget {
  const PlannerHeroHeader({
    super.key,
    required this.selectedDay,
    required this.prefs,
    required this.balance,
    required this.weekBars,
    required this.showWeek,
    required this.onToggleWeek,
    required this.onPrevDay,
    required this.onNextDay,
    required this.onSelectDay,
    required this.onOpenShapeDay,
    required this.onToggleSearch,
    required this.onOpenMore,
    required this.onBack,
    this.onTapSlice,
  });

  final DateTime selectedDay;
  final PlannerPrefs prefs;
  final DayBalanceSummary balance;
  final List<WeekDayLoadBar> weekBars;
  final bool showWeek;
  final ValueChanged<bool> onToggleWeek;
  final VoidCallback onPrevDay;
  final VoidCallback onNextDay;
  final ValueChanged<DateTime> onSelectDay;
  final VoidCallback onOpenShapeDay;
  final VoidCallback onToggleSearch;
  final VoidCallback onOpenMore;
  final VoidCallback onBack;
  final ValueChanged<HorizonSlice>? onTapSlice;

  String _dayHeadline(DateTime d, DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final norm = DateTime(d.year, d.month, d.day);
    final diff = norm.difference(today).inDays;
    final datePart = DateFormat('EEE, d MMM').format(d);
    return switch (diff) {
      0 => 'Today · $datePart',
      1 => 'Tomorrow · $datePart',
      -1 => 'Yesterday · $datePart',
      _ => datePart,
    };
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final topPadding = MediaQuery.paddingOf(context).top;
    final now = DateTime.now();
    final isToday =
        selectedDay.year == now.year &&
        selectedDay.month == now.month &&
        selectedDay.day == now.day;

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
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: CalmBluePalette.summaryShadow.withValues(alpha: 0.28),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, topPadding + 6, 12, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top chrome row: back, title, customize / search / overflow.
            Row(
              children: [
                _HeroIconButton(
                  key: const ValueKey('planner_back'),
                  icon: AppIcons.chevronLeft,
                  tooltip: 'Back',
                  onTap: onBack,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Plans',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.section.copyWith(
                          color: CalmBluePalette.summaryInk,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${prefs.dayStyle.label} · ${prefs.energyPeak.label} peak',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AscentTextStyles.caption.copyWith(
                          color: CalmBluePalette.summaryMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                _HeroIconButton(
                  key: const ValueKey('planner_shape_day'),
                  icon: AppIcons.tune,
                  tooltip: 'Shape your day',
                  onTap: onOpenShapeDay,
                ),
                _HeroIconButton(
                  key: const ValueKey('planner_search_toggle'),
                  icon: AppIcons.search,
                  tooltip: 'Search',
                  onTap: onToggleSearch,
                ),
                _HeroIconButton(
                  key: const ValueKey('planner_more_menu'),
                  icon: AppIcons.moreHoriz,
                  tooltip: 'More options',
                  onTap: onOpenMore,
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Day pager + compact Day/Week toggle.
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  _MiniPagerBtn(
                    icon: AppIcons.chevronLeft,
                    tooltip: 'Previous day',
                    onTap: () {
                      AscentHaptics.selectionClick();
                      onPrevDay();
                    },
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _dayHeadline(selectedDay, now),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AscentTextStyles.label.copyWith(
                        color: CalmBluePalette.summaryInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _MiniPagerBtn(
                    icon: AppIcons.chevronRight,
                    tooltip: 'Next day',
                    onTap: () {
                      AscentHaptics.selectionClick();
                      onNextDay();
                    },
                  ),
                  const SizedBox(width: 6),
                  MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.25,
                    child: _DayWeekToggle(
                      showWeek: showWeek,
                      onChanged: onToggleWeek,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Live charts inside a crisp translucent glass panel.
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              decoration: BoxDecoration(
                color: CalmBluePalette.glassHeaderPanelFill,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: dark
                      ? CalmBluePalette.glassHeaderRimDark
                      : CalmBluePalette.glassHeaderRimLight,
                ),
              ),
              child: AnimatedCrossFade(
                duration: const Duration(milliseconds: 220),
                crossFadeState: showWeek
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                firstChild: DayHorizonBar(
                  balance: balance,
                  now: now,
                  isToday: isToday,
                  onDarkHero: true,
                  onTapSlice: onTapSlice,
                ),
                secondChild: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WeekLoadStrip(
                      bars: weekBars,
                      selectedDay: selectedDay,
                      onSelectDay: onSelectDay,
                    ),
                    const SizedBox(height: 10),
                    Divider(height: 1, color: CalmBluePalette.summaryDivider),
                    const SizedBox(height: 10),
                    DayHorizonBar(
                      balance: balance,
                      now: now,
                      isToday: isToday,
                      onDarkHero: true,
                      onTapSlice: onTapSlice,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroIconButton extends StatelessWidget {
  const _HeroIconButton({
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
      child: Container(
        width: 44,
        height: 44,
        alignment: Alignment.center,
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: CalmBluePalette.glassHeaderTileIdle,
            shape: BoxShape.circle,
            border: Border.all(color: CalmBluePalette.summaryDivider),
          ),
          child: Icon(icon, size: 18, color: CalmBluePalette.summaryInk),
        ),
      ),
    ),
  );
}

class _MiniPagerBtn extends StatelessWidget {
  const _MiniPagerBtn({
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
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: CalmBluePalette.glassHeaderPanelFill,
          shape: BoxShape.circle,
          border: Border.all(color: CalmBluePalette.summaryDivider),
        ),
        child: Icon(icon, size: 17, color: CalmBluePalette.summaryInk),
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
      border: Border.all(color: CalmBluePalette.summaryDivider),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _TogglePill(
          label: 'Day',
          active: !showWeek,
          onTap: () => onChanged(false),
        ),
        _TogglePill(
          label: 'Wk',
          active: showWeek,
          onTap: () => onChanged(true),
        ),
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
      constraints: const BoxConstraints(minWidth: 36, minHeight: 28),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: active
            ? CalmBluePalette.glassHeaderTileActive
            : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: AscentTextStyles.caption.copyWith(
          color: active
              ? CalmBluePalette.summaryInk
              : CalmBluePalette.summaryMuted,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
    ),
  );
}
