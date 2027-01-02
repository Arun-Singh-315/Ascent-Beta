import 'package:flutter/material.dart';

import '../../../../app/theme/ascent_tokens.dart';
import '../../../../app/theme/calm_blue_palette.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/day_balance.dart';
import '../../../../core/planning/planner_models.dart';

/// Proportional horizontal stacked ribbon showing the entire waking window
/// (`wake → sleep`) broken down into Focus, Care, Meals, Errands, and Free
/// breathing room, with a live vertical **Now** marker pin.
class DayHorizonBar extends StatelessWidget {
  const DayHorizonBar({
    super.key,
    required this.balance,
    required this.now,
    required this.isToday,
    this.onDarkHero = true,
    this.compact = false,
    this.onTapSlice,
  });

  final DayBalanceSummary balance;
  final DateTime now;
  final bool isToday;
  final bool onDarkHero;

  /// When true, omits the duplicate top caption & legend row so the Hero stays
  /// slim and leaves the real timeline visible above the fold.
  final bool compact;
  final ValueChanged<HorizonSlice>? onTapSlice;

  Color _colorFor(HorizonCategory cat, AscentTokens t) => switch (cat) {
    HorizonCategory.focus =>
      onDarkHero ? CalmBluePalette.glassStatusLive : t.action,
    HorizonCategory.care =>
      onDarkHero ? CalmBluePalette.glassStatusUrgent : t.care,
    HorizonCategory.meals =>
      onDarkHero ? CalmBluePalette.glassStatusReady : t.success,
    HorizonCategory.errands =>
      onDarkHero ? CalmBluePalette.glassStatusPending : t.warning,
    HorizonCategory.free => Colors.transparent,
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final labelColor = onDarkHero
        ? CalmBluePalette.summaryMuted
        : t.labelSecondary;
    final primaryInk = onDarkHero ? CalmBluePalette.summaryInk : t.label;
    final trackColor = onDarkHero ? CalmBluePalette.summaryTrack : t.recessed;
    final nowMinute = now.hour * 60 + now.minute;
    final span = balance.windowMinutes;
    final showNow =
        isToday &&
        nowMinute >= balance.wakeMinute &&
        nowMinute <= balance.sleepMinute;
    final nowFrac = showNow
        ? ((nowMinute - balance.wakeMinute) / span).clamp(0.0, 1.0)
        : 0.0;

    final statusColor = switch (balance.loadState) {
      DayLoadState.overloaded =>
        onDarkHero ? CalmBluePalette.glassStatusUrgent : t.danger,
      DayLoadState.busy =>
        onDarkHero ? CalmBluePalette.glassStatusPending : t.warning,
      DayLoadState.balanced =>
        onDarkHero ? CalmBluePalette.glassStatusReady : t.success,
      DayLoadState.light =>
        onDarkHero ? CalmBluePalette.glassStatusLive : t.action,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compact) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '${formatDurationCompact(balance.bookedMinutes)} planned · ${formatDurationCompact(balance.freeMinutes)} free',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.tabular(
                    AscentTextStyles.meta,
                  ).copyWith(color: primaryInk, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(
                    alpha: onDarkHero ? 0.20 : 0.14,
                  ),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: statusColor.withValues(
                      alpha: onDarkHero ? 0.45 : 0.35,
                    ),
                  ),
                ),
                child: Text(
                  balance.loadState.label,
                  style: AscentTextStyles.caption.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Semantics(
              label:
                  'Day horizon from ${formatMinuteOfDay(balance.wakeMinute)} to ${formatMinuteOfDay(balance.sleepMinute)}. ${formatDurationCompact(balance.bookedMinutes)} booked, ${formatDurationCompact(balance.freeMinutes)} free.',
              child: SizedBox(
                height: 22,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.centerLeft,
                  children: [
                    // Base hollow track.
                    Container(
                      height: 14,
                      decoration: BoxDecoration(
                        color: trackColor,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: onDarkHero
                              ? CalmBluePalette.summaryDivider
                              : t.separator,
                        ),
                      ),
                    ),
                    // Stacked proportional segments.
                    ClipRRect(
                      borderRadius: BorderRadius.circular(7),
                      child: SizedBox(
                        height: 14,
                        width: width,
                        child: Row(
                          children: [
                            for (final sl in balance.horizonSlices)
                              if (sl.minutes > 0)
                                Expanded(
                                  flex: sl.minutes,
                                  child: GestureDetector(
                                    onTap:
                                        sl.blockId == null || onTapSlice == null
                                        ? null
                                        : () => onTapSlice!(sl),
                                    child: Container(
                                      margin: EdgeInsets.symmetric(
                                        horizontal:
                                            sl.category == HorizonCategory.free
                                            ? 0
                                            : 0.75,
                                      ),
                                      color: _colorFor(sl.category, t),
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                    // Crisp live "Now" vertical marker.
                    if (showNow)
                      Positioned(
                        left: (width * nowFrac - 1.5).clamp(0.0, width - 3),
                        top: 0,
                        bottom: 0,
                        child: Column(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: onDarkHero
                                    ? CalmBluePalette.summaryInk
                                    : t.label,
                              ),
                            ),
                            Expanded(
                              child: Container(
                                width: 2,
                                color: onDarkHero
                                    ? CalmBluePalette.summaryInk
                                    : t.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Text(
              formatMinuteOfDay(balance.wakeMinute),
              maxLines: 1,
              style: AscentTextStyles.tabular(
                AscentTextStyles.caption,
              ).copyWith(color: labelColor),
            ),
            if (showNow)
              Expanded(
                child: Text(
                  'Now ${formatMinuteOfDay(nowMinute)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AscentTextStyles.tabular(
                    AscentTextStyles.caption,
                  ).copyWith(color: primaryInk, fontWeight: FontWeight.w600),
                ),
              )
            else
              const Spacer(),
            Text(
              formatMinuteOfDay(balance.sleepMinute),
              maxLines: 1,
              textAlign: TextAlign.right,
              style: AscentTextStyles.tabular(
                AscentTextStyles.caption,
              ).copyWith(color: labelColor),
            ),
          ],
        ),
        if (!compact) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _LegendDot(
                color: _colorFor(HorizonCategory.focus, t),
                label: 'Focus ${formatDurationCompact(balance.focusMinutes)}',
                ink: labelColor,
              ),
              _LegendDot(
                color: _colorFor(HorizonCategory.meals, t),
                label: 'Meals ${formatDurationCompact(balance.mealMinutes)}',
                ink: labelColor,
              ),
              if (balance.careMinutes > 0)
                _LegendDot(
                  color: _colorFor(HorizonCategory.care, t),
                  label: 'Care ${formatDurationCompact(balance.careMinutes)}',
                  ink: labelColor,
                ),
              _LegendDot(
                color: _colorFor(HorizonCategory.errands, t),
                label: 'Tasks ${formatDurationCompact(balance.errandMinutes)}',
                ink: labelColor,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({
    required this.color,
    required this.label,
    required this.ink,
  });

  final Color color;
  final String label;
  final Color ink;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: AscentTextStyles.tabular(
          AscentTextStyles.caption,
        ).copyWith(color: ink, fontWeight: FontWeight.w500),
      ),
    ],
  );
}
