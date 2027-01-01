import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../app/theme/calm_blue_palette.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/day_balance.dart';
import '../../../../core/planning/day_planner_provider.dart';
import '../../../../core/planning/planner_models.dart';
import '../../../../core/services/haptics.dart';

/// Interactive 7-day load sparkline (`Mon–Sun`) inside the Harbor Navy Hero.
/// Tap any day bar to jump straight to planning that day.
class WeekLoadStrip extends StatelessWidget {
  const WeekLoadStrip({
    super.key,
    required this.bars,
    required this.selectedDay,
    required this.onSelectDay,
  });

  final List<WeekDayLoadBar> bars;
  final DateTime selectedDay;
  final ValueChanged<DateTime> onSelectDay;

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 76,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final bar in bars) ...[
            Expanded(
              child: _BarCell(
                bar: bar,
                selected: _sameDay(bar.day, selectedDay),
                onTap: () {
                  AscentHaptics.selectionClick();
                  onSelectDay(bar.day);
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BarCell extends StatelessWidget {
  const _BarCell({
    required this.bar,
    required this.selected,
    required this.onTap,
  });

  final WeekDayLoadBar bar;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dayLetter = DateFormat('E').format(bar.day).substring(0, 1);
    final fillColor = switch (bar.loadState) {
      DayLoadState.overloaded => CalmBluePalette.glassStatusUrgent,
      DayLoadState.busy => CalmBluePalette.glassStatusPending,
      DayLoadState.balanced => CalmBluePalette.glassStatusReady,
      DayLoadState.light => CalmBluePalette.glassStatusLive,
    };
    final barHeight = bar.bookedMinutes <= 0
        ? 4.0
        : (8.0 + bar.fraction * 28.0).clamp(6.0, 36.0);

    return Semantics(
      button: true,
      selected: selected,
      label:
          '${DateFormat('EEEE d MMMM').format(bar.day)}, ${formatDurationCompact(bar.bookedMinutes)} planned',
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: selected
                ? CalmBluePalette.glassHeaderTileActive
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: selected
                ? Border.all(color: CalmBluePalette.glassHeaderRimLight)
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                bar.bookedMinutes == 0
                    ? '–'
                    : '${(bar.bookedMinutes / 60).toStringAsFixed(bar.bookedMinutes % 60 == 0 ? 0 : 1)}h',
                maxLines: 1,
                style: AscentTextStyles.tabular(AscentTextStyles.caption)
                    .copyWith(
                      fontSize: 10,
                      color: selected
                          ? CalmBluePalette.summaryInk
                          : CalmBluePalette.summaryMuted,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    ),
              ),
              const SizedBox(height: 4),
              AnimatedContainer(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                width: selected ? 14 : 10,
                height: barHeight,
                decoration: BoxDecoration(
                  color: bar.bookedMinutes == 0
                      ? CalmBluePalette.summaryTrack
                      : fillColor.withValues(alpha: selected ? 1.0 : 0.72),
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                dayLetter,
                style: AscentTextStyles.caption.copyWith(
                  fontSize: 11,
                  color: selected
                      ? CalmBluePalette.summaryInk
                      : CalmBluePalette.summaryMuted,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
