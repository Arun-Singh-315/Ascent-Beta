import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme/ascent_tokens.dart';
import '../../../app/theme/calm_blue_palette.dart';
import '../../../app/theme/text_styles.dart';
import '../../../core/database/app_database.dart';
import '../../../core/planning/auto_scheduler.dart';
import '../../../core/planning/day_balance.dart';
import '../../../core/planning/day_planner_provider.dart';
import '../../../core/planning/day_scheduler.dart';
import '../../../core/planning/energy_curve.dart';
import '../../../core/planning/planner_models.dart';
import '../../../core/providers/database_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../sheets/meal_editor_sheet.dart';
import 'charts/energy_curve_ribbon.dart';
import 'charts/fuel_anchor_strip.dart';
import 'charts/time_mix_ring.dart';
import 'timeline_block_card.dart';

class _TimelineEntry {
  const _TimelineEntry({required this.sortMinute, required this.widget});
  final int sortMinute;
  final Widget widget;
}

/// Complete **Day** lens inside the Unified Planning Hub:
/// - Collapsible Time-Mix Donut Ring + Circadian Energy Curve
/// - Fuel & Hydration anchor strip (synced with Nourish & Water)
/// - Yesterday's Carry-Over tray (1-tap energy-smart slotting)
/// - Proportional timeline grouped by Morning / Afternoon / Evening
///   with locked Care doses, energy/overlap warnings, free-gap slots, and live Now line!
class DayLensView extends ConsumerStatefulWidget {
  const DayLensView({
    super.key,
    required this.snapshot,
    required this.onJumpMeals,
    required this.onSlotAtMinute,
  });

  final DayPlannerSnapshot snapshot;
  final VoidCallback onJumpMeals;
  final ValueChanged<int> onSlotAtMinute;

  @override
  ConsumerState<DayLensView> createState() => _DayLensViewState();
}

class _DayLensViewState extends ConsumerState<DayLensView> {
  bool _balanceExpanded = true;

  Future<void> _completeTask(int taskId) async {
    final dao = ref.read(taskDaoProvider);
    final undo = await dao.completeWithUndo(taskId);
    if (!mounted) return;
    if (undo == null) {
      AscentSnackBar.show(
        context,
        message: 'Open this timer to finish it.',
        actionLabel: 'Focus',
        onAction: () => context.push('/focus?taskId=$taskId'),
      );
      return;
    }
    AscentHaptics.lightImpact();
    AscentSnackBar.undo(
      context,
      message: 'Marked done',
      onUndo: () => dao.undoCompletion(undo),
    );
  }

  Future<void> _moveTaskToMinute(int taskId, int minuteOfDay) async {
    final day = widget.snapshot.day;
    final nextAt = DateTime(
      day.year,
      day.month,
      day.day,
      minuteOfDay ~/ 60,
      minuteOfDay % 60,
    );
    final db = ref.read(databaseProvider);
    final existing = await (db.select(
      db.taskTable,
    )..where((t) => t.id.equals(taskId))).getSingleOrNull();
    if (existing == null) return;
    final prevDate = existing.plannedDate;
    await (db.update(db.taskTable)..where((t) => t.id.equals(taskId))).write(
      TaskTableCompanion(plannedDate: Value(nextAt)),
    );
    AscentHaptics.lightImpact();
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message: 'Moved to ${formatMinuteOfDay(minuteOfDay)}',
      onUndo: () async {
        await (db.update(db.taskTable)..where((t) => t.id.equals(taskId)))
            .write(TaskTableCompanion(plannedDate: Value(prevDate)));
      },
    );
  }

  Future<void> _bringCarryOver(Task task) async {
    final snap = widget.snapshot;
    final dur = (task.estimatedMinutes ?? 0) > 0 ? task.estimatedMinutes! : 30;
    final now = DateTime.now();
    final isToday =
        snap.day.year == now.year &&
        snap.day.month == now.month &&
        snap.day.day == now.day;
    final slot = suggestBestSlot(
      durationMinutes: dur,
      busyBlocks: snap.schedule.busyBlocks,
      meals: snap.meals,
      prefs: snap.prefs,
      earliestMinute: isToday ? (now.hour * 60 + now.minute + 10) : 0,
      preferHighEnergy: dur >= 40,
    );
    final targetMin = slot?.startMinute ?? (snap.prefs.wakeMinute + 60);
    await _moveTaskToMinute(task.id, targetMin);
  }

  List<Widget> _buildTimelineWidgets() {
    final snap = widget.snapshot;
    final t = context.tokens;
    final now = DateTime.now();
    final isToday =
        snap.day.year == now.year &&
        snap.day.month == now.month &&
        snap.day.day == now.day;
    final nowMin = now.hour * 60 + now.minute;
    final dateKey = plannerDateKey(snap.day);

    final entries = <_TimelineEntry>[];
    final busyBlocks = snap.schedule.busyBlocks;

    // 1. Tasks, Care doses, and Reminders from live schedule.
    for (final b in busyBlocks) {
      final startMin = b.start.hour * 60 + b.start.minute;
      final dur = b.minutes;
      final conflicts = busyBlocks
          .where((other) => other.id != b.id && other.overlaps(b.start, b.end))
          .toList();
      String? warn;
      String? warnLabel;
      VoidCallback? warnAction;
      if (b.kind == BusyKind.task && b.taskId != null) {
        if (conflicts.isNotEmpty) {
          final slot = suggestBestSlot(
            durationMinutes: dur,
            busyBlocks: busyBlocks.where((o) => o.id != b.id).toList(),
            meals: snap.meals,
            prefs: snap.prefs,
            earliestMinute: b.end.hour * 60 + b.end.minute,
          );
          warn = 'Overlaps ${conflicts.first.title}';
          if (slot != null) {
            warnLabel = 'Move ${formatMinuteOfDay(slot.startMinute)}';
            warnAction = () => _moveTaskToMinute(b.taskId!, slot.startMinute);
          }
        } else {
          final eWarn = energyFitWarning(
            startMinute: startMin,
            durationMinutes: dur,
            peak: snap.prefs.energyPeak,
            wakeMinute: snap.prefs.wakeMinute,
            sleepMinute: snap.prefs.sleepMinute,
          );
          if (eWarn != null) {
            final slot = suggestBestSlot(
              durationMinutes: dur,
              busyBlocks: busyBlocks.where((o) => o.id != b.id).toList(),
              meals: snap.meals,
              prefs: snap.prefs,
              preferHighEnergy: true,
            );
            warn = eWarn;
            if (slot != null && slot.startMinute != startMin) {
              warnLabel = 'Move ${formatMinuteOfDay(slot.startMinute)}';
              warnAction = () => _moveTaskToMinute(b.taskId!, slot.startMinute);
            }
          }
        }
      }

      final isFocus = b.kind == BusyKind.task && dur >= 40;
      entries.add(
        _TimelineEntry(
          sortMinute: startMin,
          widget: TimelineBlockCard(
            timeLabel: formatMinuteOfDay(startMin),
            title: b.title,
            kind: switch (b.kind) {
              BusyKind.care => TimelineRailKind.care,
              BusyKind.reminder => TimelineRailKind.warning,
              BusyKind.task =>
                isFocus ? TimelineRailKind.focus : TimelineRailKind.task,
              BusyKind.quiet => TimelineRailKind.task,
            },
            subtitle: switch (b.kind) {
              BusyKind.care => 'Care plan · locked',
              BusyKind.reminder => 'Reminder',
              BusyKind.task => isFocus ? 'Focus block' : 'To-do',
              BusyKind.quiet => null,
            },
            durationMinutes: b.kind == BusyKind.care ? null : dur,
            isLocked: b.kind == BusyKind.care,
            isTimed: isFocus,
            warningText: warn,
            warningActionLabel: warnLabel,
            onWarningAction: warnAction,
            onTap: b.taskId != null
                ? () => context.push('/things?focus=${b.taskId}')
                : b.kind == BusyKind.care
                ? () => context.push('/medicine')
                : () => context.push('/reminders'),
            onPrimaryAction: b.taskId != null
                ? () => isFocus
                      ? context.push('/focus?taskId=${b.taskId}')
                      : _completeTask(b.taskId!)
                : null,
            primaryActionTooltip: isFocus ? 'Start focus timer' : 'Mark done',
          ),
        ),
      );
    }

    // 2. Planned Meal anchors inline on the timeline!
    for (final m in snap.meals) {
      if (!m.enabled || !m.isPlanned) continue;
      entries.add(
        _TimelineEntry(
          sortMinute: m.effectiveMinute,
          widget: TimelineBlockCard(
            timeLabel: formatMinuteOfDay(m.effectiveMinute),
            title: m.title,
            kind: TimelineRailKind.meal,
            subtitle: '${m.kind.label} · Nourish',
            durationMinutes: m.effectiveDuration,
            isDone: m.isDone,
            onTap: () =>
                showMealEditorSheet(context, dateKey: dateKey, slot: m),
          ),
        ),
      );
    }

    // 3. Free breathing-room slots (`>= 30m`) from the DayHorizon slices!
    for (final sl in snap.balance.horizonSlices) {
      if (sl.category == HorizonCategory.free && sl.minutes >= 30) {
        // Keep compact: show at most the key free gaps inside waking hours.
        entries.add(
          _TimelineEntry(
            sortMinute: sl.startMinute,
            widget: FreeGapSlot(
              startMinute: sl.startMinute,
              durationMinutes: sl.minutes,
              onTap: () => widget.onSlotAtMinute(sl.startMinute),
            ),
          ),
        );
      }
    }

    // 4. Live Now line.
    if (isToday &&
        nowMin >= snap.prefs.wakeMinute &&
        nowMin <= snap.prefs.sleepMinute) {
      entries.add(
        _TimelineEntry(
          sortMinute: nowMin,
          widget: NowTimelineLine(label: formatMinuteOfDay(nowMin)),
        ),
      );
    }

    entries.sort((a, b) => a.sortMinute.compareTo(b.sortMinute));

    // Group cleanly under Morning / Afternoon / Evening headings.
    final widgets = <Widget>[];
    String? lastPeriod;
    String periodOf(int m) => m < 12 * 60
        ? 'MORNING'
        : m < 17 * 60
        ? 'AFTERNOON'
        : 'EVENING';

    for (final e in entries) {
      final p = periodOf(e.sortMinute);
      if (p != lastPeriod) {
        lastPeriod = p;
        widgets.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
            child: Text(
              p,
              style: AscentTextStyles.eyebrow.copyWith(
                color: t.labelTertiary,
                letterSpacing: 0.9,
              ),
            ),
          ),
        );
      }
      widgets.add(e.widget);
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final snap = widget.snapshot;
    final dateKey = plannerDateKey(snap.day);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Collapsible Day Balance Card: TimeMixRing + EnergyCurveRibbon!
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: dark ? t.separator : CalmBluePalette.homeCardEdge,
            ),
            boxShadow: dark
                ? null
                : [
                    BoxShadow(
                      color: CalmBluePalette.cardShadow.withValues(alpha: 0.08),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  AscentHaptics.selectionClick();
                  setState(() => _balanceExpanded = !_balanceExpanded);
                },
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'TIME BALANCE & ENERGY',
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: t.labelTertiary,
                        ),
                      ),
                    ),
                    Icon(
                      _balanceExpanded
                          ? AppIcons.keyboardArrowUp
                          : AppIcons.keyboardArrowDown,
                      size: 18,
                      color: t.labelSecondary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TimeMixRing(
                balance: snap.balance,
                size: _balanceExpanded ? 92 : 68,
                expanded: _balanceExpanded,
              ),
              if (_balanceExpanded) ...[
                const SizedBox(height: 14),
                Divider(height: 1, color: t.separator),
                const SizedBox(height: 12),
                EnergyCurveRibbon(
                  peak: snap.prefs.energyPeak,
                  wakeMinute: snap.prefs.wakeMinute,
                  sleepMinute: snap.prefs.sleepMinute,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Fuel & Hydration Readiness Strip (Nourish + Water)
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: dark ? t.separator : CalmBluePalette.homeCardEdge,
            ),
            boxShadow: dark
                ? null
                : [
                    BoxShadow(
                      color: CalmBluePalette.cardShadow.withValues(alpha: 0.06),
                      blurRadius: 10,
                      offset: const Offset(0, 2),
                    ),
                  ],
          ),
          child: FuelAnchorStrip(
            meals: snap.meals,
            waterMl: snap.waterMl,
            waterGoalMl: snap.waterGoalMl,
            onTapMeal: (slot) =>
                showMealEditorSheet(context, dateKey: dateKey, slot: slot),
            onTapWater: () => context.push('/hydration'),
          ),
        ),

        // Carry-Over from yesterday (only shown when open items exist)
        if (snap.carryOver.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.actionTint.withValues(alpha: dark ? 0.55 : 0.72),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: t.action.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(AppIcons.history, size: 16, color: t.action),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'OPEN FROM BEFORE (${snap.carryOver.length})',
                        style: AscentTextStyles.eyebrow.copyWith(
                          color: t.action,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final task in snap.carryOver.take(3)) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            task.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AscentTextStyles.meta.copyWith(
                              color: t.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        AscentButton.tonal(
                          compact: true,
                          label: 'Slot today',
                          onPressed: () => _bringCarryOver(task),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],

        // Proportional visual timeline
        ..._buildTimelineWidgets(),
      ],
    );
  }
}
