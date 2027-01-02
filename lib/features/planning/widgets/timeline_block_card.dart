import 'package:flutter/material.dart';

import '../../../../app/theme/ascent_tokens.dart';
import '../../../../app/theme/calm_blue_palette.dart';
import '../../../../app/theme/text_styles.dart';
import '../../../../core/planning/planner_models.dart';
import '../../../../core/services/haptics.dart';
import '../../../../shared/icons/app_icons.dart';

/// Semantic rail tint for blocks on the timeline.
enum TimelineRailKind { focus, care, meal, task, warning }

/// Crisp elevated timeline block card with a 4 px semantic left rail, clear
/// time column, locked/action icons, and zero white-on-white washout.
class TimelineBlockCard extends StatelessWidget {
  const TimelineBlockCard({
    super.key,
    required this.timeLabel,
    required this.title,
    required this.kind,
    this.subtitle,
    this.durationMinutes,
    this.isLocked = false,
    this.isDone = false,
    this.isTimed = false,
    this.warningText,
    this.warningActionLabel,
    this.onWarningAction,
    this.onTap,
    this.onPrimaryAction,
    this.primaryActionTooltip,
    this.dragTargetActive = false,
  });

  final String timeLabel;
  final String title;
  final TimelineRailKind kind;
  final String? subtitle;
  final int? durationMinutes;
  final bool isLocked;
  final bool isDone;
  final bool isTimed;
  final String? warningText;
  final String? warningActionLabel;
  final VoidCallback? onWarningAction;
  final VoidCallback? onTap;
  final VoidCallback? onPrimaryAction;
  final String? primaryActionTooltip;
  final bool dragTargetActive;

  /// *Structured*-inspired proportional height so longer deep-work sessions
  /// carry unmistakable visual weight on the timeline.
  double _minHeight() {
    final m = durationMinutes;
    if (m == null || isLocked) return 56;
    if (m <= 20) return 56;
    if (m <= 35) return 64;
    if (m <= 50) return 72;
    if (m <= 75) return 84;
    if (m <= 105) return 96;
    return 108;
  }

  Color _accent(AscentTokens t) => switch (kind) {
    TimelineRailKind.focus => t.action,
    TimelineRailKind.care => t.care,
    TimelineRailKind.meal => t.success,
    TimelineRailKind.task => t.focus,
    TimelineRailKind.warning => t.warning,
  };

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = _accent(t);
    final bg = isLocked
        ? t.recessed.withValues(alpha: dark ? 0.85 : 0.72)
        : warningText != null
        ? t.warning.withValues(alpha: dark ? 0.14 : 0.08)
        : t.surface;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap == null
              ? null
              : () {
                  AscentHaptics.selectionClick();
                  onTap!();
                },
          child: Container(
            constraints: BoxConstraints(minHeight: _minHeight()),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: dragTargetActive || warningText != null
                    ? t.warning.withValues(
                        alpha: dragTargetActive ? 0.85 : 0.45,
                      )
                    : dark
                    ? t.separator
                    : CalmBluePalette.homeCardEdge,
                width: dragTargetActive ? 1.8 : 1.0,
              ),
              boxShadow: dark
                  ? null
                  : [
                      BoxShadow(
                        color: CalmBluePalette.cardShadow.withValues(
                          alpha: 0.08,
                        ),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ],
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(width: 4, color: isDone ? t.success : accent),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              SizedBox(
                                width: 64,
                                child: Text(
                                  timeLabel,
                                  maxLines: 1,
                                  style:
                                      AscentTextStyles.tabular(
                                        AscentTextStyles.caption,
                                      ).copyWith(
                                        color: isDone
                                            ? t.labelTertiary
                                            : accent,
                                        fontWeight: FontWeight.w700,
                                      ),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: AscentTextStyles.label.copyWith(
                                        color: isDone
                                            ? t.labelSecondary
                                            : t.label,
                                        decoration: isDone
                                            ? TextDecoration.lineThrough
                                            : null,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if (subtitle != null ||
                                        durationMinutes != null) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        [
                                          if (durationMinutes != null)
                                            formatDurationCompact(
                                              durationMinutes!,
                                            ),
                                          if (subtitle != null &&
                                              subtitle!.isNotEmpty)
                                            subtitle!,
                                        ].join(' · '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AscentTextStyles.caption
                                            .copyWith(color: t.labelTertiary),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              if (isLocked)
                                Padding(
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Icon(
                                    AppIcons.lockOutline,
                                    size: 16,
                                    color: t.labelTertiary,
                                  ),
                                )
                              else if (onPrimaryAction != null)
                                Semantics(
                                  button: true,
                                  label: primaryActionTooltip ?? 'Action',
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: () {
                                      AscentHaptics.lightImpact();
                                      onPrimaryAction!();
                                    },
                                    child: Container(
                                      width: 44,
                                      height: 44,
                                      alignment: Alignment.center,
                                      child: Container(
                                        width: 30,
                                        height: 30,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: isDone
                                              ? t.success.withValues(
                                                  alpha: 0.16,
                                                )
                                              : isTimed
                                              ? accent.withValues(alpha: 0.14)
                                              : Colors.transparent,
                                          border: Border.all(
                                            color: isDone
                                                ? t.success
                                                : accent.withValues(
                                                    alpha: 0.65,
                                                  ),
                                          ),
                                        ),
                                        child: Icon(
                                          isDone
                                              ? AppIcons.check
                                              : isTimed
                                              ? AppIcons.playArrow
                                              : AppIcons.check,
                                          size: 16,
                                          color: isDone
                                              ? t.success
                                              : isTimed
                                              ? accent
                                              : t.labelTertiary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (warningText != null) ...[
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Icon(
                                  AppIcons.warningAmber,
                                  size: 14,
                                  color: t.warning,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    warningText!,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: AscentTextStyles.caption.copyWith(
                                      color: t.warning,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                if (warningActionLabel != null &&
                                    onWarningAction != null) ...[
                                  const SizedBox(width: 6),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(999),
                                    onTap: onWarningAction,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: t.warning.withValues(
                                          alpha: 0.16,
                                        ),
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      child: Text(
                                        warningActionLabel!,
                                        style: AscentTextStyles.caption
                                            .copyWith(
                                              color: t.warning,
                                              fontWeight: FontWeight.w700,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Recessed tappable breathing-room capsule shown between blocks on the
/// timeline (`1h 15m free · + Slot`).
class FreeGapSlot extends StatelessWidget {
  const FreeGapSlot({
    super.key,
    required this.startMinute,
    required this.durationMinutes,
    required this.onTap,
  });

  final int startMinute;
  final int durationMinutes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          AscentHaptics.selectionClick();
          onTap();
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: t.recessed.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: t.separator),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: Text(
                  formatMinuteOfDay(startMinute),
                  style: AscentTextStyles.tabular(
                    AscentTextStyles.caption,
                  ).copyWith(color: t.labelTertiary),
                ),
              ),
              Expanded(
                child: Text(
                  '${formatDurationCompact(durationMinutes)} free',
                  style: AscentTextStyles.caption.copyWith(
                    color: t.labelSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Icon(AppIcons.add, size: 15, color: t.action),
              const SizedBox(width: 3),
              Text(
                'Slot',
                style: AscentTextStyles.caption.copyWith(
                  color: t.action,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Crisp horizontal **Now** indicator cutting through the live timeline.
class NowTimelineLine extends StatelessWidget {
  const NowTimelineLine({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: t.action, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            'NOW · $label',
            style: AscentTextStyles.tabular(AscentTextStyles.caption).copyWith(
              color: t.action,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 1.5, color: t.action)),
        ],
      ),
    );
  }
}
