import 'package:drift/drift.dart' hide Column;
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
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_providers.dart';
import '../../../core/travel/booking_service.dart';
import '../../../core/travel/travel_providers.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_button.dart';
import '../../../shared/widgets/ascent_snack_bar.dart';
import '../sheets/block_inspector_sheet.dart';
import '../sheets/meal_editor_sheet.dart';
import 'charts/energy_curve_ribbon.dart';
import 'charts/fuel_anchor_strip.dart';
import 'charts/time_mix_ring.dart';
import 'evening_shutdown_strip.dart';
import 'timeline_block_card.dart';

class _TimelineEntry {
  const _TimelineEntry({required this.sortMinute, required this.widget});
  final int sortMinute;
  final Widget widget;
}

/// Execution-first **Day** lens:
/// - Compact 1-row Glance Bar (`Insights ▾` · `💧 Water` · `↻ Carry-over`) so
///   **your real day timeline starts immediately above the fold!**
/// - Tap `Insights` to expand `TimeMixRing`, `EnergyCurveRibbon` (with live
///   `Now` dot & axis labels), and `FuelAnchorStrip`.
/// - Tap **any** task block to open the full `BlockInspectorSheet` (edit title,
///   duration slider, `-15/+15/+30m`, Tomorrow, Start Focus, Delete w/ Undo!).
class DayLensView extends ConsumerStatefulWidget {
  const DayLensView({
    super.key,
    required this.snapshot,
    required this.now,
    required this.onJumpMeals,
    required this.onSlotAtMinute,
  });

  final DayPlannerSnapshot snapshot;
  final DateTime now;
  final VoidCallback onJumpMeals;
  final ValueChanged<int> onSlotAtMinute;

  @override
  ConsumerState<DayLensView> createState() => _DayLensViewState();
}

class _DayLensViewState extends ConsumerState<DayLensView> {
  bool _insightsOpen = false;
  bool _carryOpen = false;

  String _shutdownPrefKey(DateTime day) =>
      'ascent_shutdown_dismissed_v1:${plannerDateKey(day)}';

  bool _isShutdownDismissed(DateTime day) =>
      ref.read(sharedPreferencesProvider).getBool(_shutdownPrefKey(day)) ??
      false;

  Future<void> _dismissShutdown(DateTime day) async {
    await ref
        .read(sharedPreferencesProvider)
        .setBool(_shutdownPrefKey(day), true);
    if (mounted) setState(() {});
  }

  List<BusyBlock> _overlappingTasksToday() {
    final busy = widget.snapshot.schedule.busyBlocks;
    return [
      for (final b in busy)
        if (b.kind == BusyKind.task &&
            b.taskId != null &&
            busy.any((o) => o.id != b.id && o.overlaps(b.start, b.end)))
          b,
    ];
  }

  Future<void> _autoBalanceDay() async {
    final snap = widget.snapshot;
    final now = widget.now;
    final isToday =
        snap.day.year == now.year &&
        snap.day.month == now.month &&
        snap.day.day == now.day;
    final overlapping = _overlappingTasksToday();
    final overlapIds = {for (final b in overlapping) b.id};
    final fixedBlocks = [
      for (final b in snap.schedule.busyBlocks)
        if (!overlapIds.contains(b.id)) b,
    ];
    final pending = [
      for (final b in overlapping)
        (id: b.taskId!, title: b.title, minutes: b.minutes),
      for (final task in snap.carryOver)
        (
          id: task.id,
          title: task.title,
          minutes: (task.estimatedMinutes ?? 0) > 0
              ? task.estimatedMinutes!
              : 30,
        ),
    ];
    if (pending.isEmpty) {
      AscentSnackBar.show(
        context,
        message: 'Everything on this day is already placed.',
      );
      return;
    }
    final plan = computeAutoBalancePlan(
      day: snap.day,
      existingBlocks: fixedBlocks,
      pendingTasks: pending,
      meals: snap.meals,
      prefs: snap.prefs,
      earliestMinute: isToday ? (now.hour * 60 + now.minute + 10) : 0,
    );
    if (plan.isEmpty) {
      AscentSnackBar.show(
        context,
        message: 'No open slot left today — try tomorrow.',
      );
      return;
    }
    final db = ref.read(databaseProvider);
    final prevDates = <int, DateTime?>{};
    for (final entry in plan.entries) {
      final row = await (db.select(
        db.taskTable,
      )..where((t) => t.id.equals(entry.key))).getSingleOrNull();
      if (row == null) continue;
      prevDates[entry.key] = row.plannedDate;
      await (db.update(db.taskTable)..where((t) => t.id.equals(entry.key)))
          .write(TaskTableCompanion(plannedDate: Value(entry.value)));
    }
    AscentHaptics.lightImpact();
    if (!mounted) return;
    AscentSnackBar.undo(
      context,
      message:
          'Balanced ${prevDates.length} block${prevDates.length == 1 ? '' : 's'} into free slots',
      onUndo: () async {
        for (final entry in prevDates.entries) {
          await (db.update(db.taskTable)..where((t) => t.id.equals(entry.key)))
              .write(TaskTableCompanion(plannedDate: Value(entry.value)));
        }
      },
    );
  }

  Future<void> _moveOpenToTomorrow(List<BusyBlock> openBlocks) async {
    final db = ref.read(databaseProvider);
    final prevDates = <int, DateTime?>{};
    for (final b in openBlocks) {
      final id = b.taskId;
      if (id == null) continue;
      final row = await (db.select(
        db.taskTable,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (row == null) continue;
      prevDates[id] = row.plannedDate;
      final pd = row.plannedDate ?? b.start;
      final nextAt = DateTime(
        pd.year,
        pd.month,
        pd.day + 1,
        pd.hour,
        pd.minute,
      );
      await (db.update(db.taskTable)..where((t) => t.id.equals(id))).write(
        TaskTableCompanion(plannedDate: Value(nextAt)),
      );
    }
    await _dismissShutdown(widget.snapshot.day);
    if (!mounted || prevDates.isEmpty) return;
    AscentSnackBar.undo(
      context,
      message:
          'Moved ${prevDates.length} item${prevDates.length == 1 ? '' : 's'} to tomorrow',
      onUndo: () async {
        for (final entry in prevDates.entries) {
          await (db.update(db.taskTable)..where((t) => t.id.equals(entry.key)))
              .write(TaskTableCompanion(plannedDate: Value(entry.value)));
        }
      },
    );
  }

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
    final now = widget.now;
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
    final now = widget.now;
    final isToday =
        snap.day.year == now.year &&
        snap.day.month == now.month &&
        snap.day.day == now.day;
    final nowMin = now.hour * 60 + now.minute;
    final dateKey = plannerDateKey(snap.day);

    final entries = <_TimelineEntry>[];
    final busyBlocks = snap.schedule.busyBlocks;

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
      final blockWidget = TimelineBlockCard(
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
            ? () => showBlockInspectorSheet(
                context,
                taskId: b.taskId!,
                initialTitle: b.title,
                initialStart: b.start,
                initialMinutes: dur,
                isFocusBlock: isFocus,
              )
            : b.kind == BusyKind.care
            ? () => context.push('/medicine')
            : () => context.push('/reminders'),
        onPrimaryAction: b.taskId != null
            ? () => isFocus
                  ? context.push('/focus?taskId=${b.taskId}')
                  : _completeTask(b.taskId!)
            : null,
        primaryActionTooltip: isFocus ? 'Start focus timer' : 'Mark done',
      );

      final draggableWidget = b.kind == BusyKind.task && b.taskId != null
          ? LongPressDraggable<(int taskId, int duration)>(
              data: (b.taskId!, dur),
              onDragStarted: () => AscentHaptics.selectionClick(),
              feedback: Material(
                color: Colors.transparent,
                elevation: 8,
                borderRadius: BorderRadius.circular(16),
                child: SizedBox(
                  width: 280,
                  child: Opacity(opacity: 0.92, child: blockWidget),
                ),
              ),
              childWhenDragging: Opacity(opacity: 0.35, child: blockWidget),
              child: blockWidget,
            )
          : blockWidget;

      entries.add(
        _TimelineEntry(sortMinute: startMin, widget: draggableWidget),
      );
    }

    // Plan <-> Travel awareness: show real active flight/train/bus legs on
    // this day as locked Travel blocks so work sessions never collide.
    final trips = ref.watch(tripsProvider).value ?? const [];
    final dayStart = DateTime(snap.day.year, snap.day.month, snap.day.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    for (final tv in trips) {
      if (tv.ended) continue;
      final bks = ref.watch(tripBookingsProvider(tv.id)).value ?? const [];
      for (final bk in bks) {
        if (bk.cancelled || !bk.kind.moves || isDocBooking(bk)) continue;
        final st = bk.row.startAt;
        if (st.isBefore(dayStart) || !st.isBefore(dayEnd)) continue;
        final startMin = st.hour * 60 + st.minute;
        final dur = bk.row.endAt != null && bk.row.endAt!.isAfter(st)
            ? bk.row.endAt!.difference(st).inMinutes.clamp(15, 720)
            : 60;
        entries.add(
          _TimelineEntry(
            sortMinute: startMin,
            widget: TimelineBlockCard(
              timeLabel: formatMinuteOfDay(startMin),
              title: bk.headline,
              kind: TimelineRailKind.care,
              subtitle: 'Travel · locked',
              durationMinutes: dur,
              isLocked: true,
              onTap: () => context.push('/travel/booking?id=${bk.id}'),
            ),
          ),
        );
      }
    }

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

    // Show free gaps `>= 45m` so the timeline stays scannable and calm.
    // Acts as a live drag-to-reschedule drop zone with amber conflict feedback!
    for (final sl in snap.balance.horizonSlices) {
      if (sl.category == HorizonCategory.free && sl.minutes >= 45) {
        entries.add(
          _TimelineEntry(
            sortMinute: sl.startMinute,
            widget: DragTarget<(int taskId, int duration)>(
              onAcceptWithDetails: (details) =>
                  _moveTaskToMinute(details.data.$1, sl.startMinute),
              builder: (_, candidateData, _) {
                final hovering = candidateData.isNotEmpty;
                final tightFit =
                    hovering && candidateData.first!.$2 > sl.minutes;
                final slotWidget = FreeGapSlot(
                  startMinute: sl.startMinute,
                  durationMinutes: sl.minutes,
                  onTap: () => widget.onSlotAtMinute(sl.startMinute),
                );
                if (!hovering) return slotWidget;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: tightFit ? t.warning : t.action,
                      width: 1.8,
                    ),
                    color: (tightFit ? t.warning : t.action).withValues(
                      alpha: 0.1,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      slotWidget,
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        child: Text(
                          tightFit
                              ? 'Tight fit · may overlap next item'
                              : 'Drop to move to ${formatMinuteOfDay(sl.startMinute)}',
                          style: AscentTextStyles.caption.copyWith(
                            color: tightFit ? t.warning : t.action,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
      }
    }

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
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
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
    final nowMin = widget.now.hour * 60 + widget.now.minute;
    final waterL = (snap.waterMl / 1000).toStringAsFixed(1);
    final goalL = (snap.waterGoalMl / 1000).toStringAsFixed(1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Compact 1-row Glance Bar so the real timeline starts ABOVE the fold!
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _GlancePill(
                key: const ValueKey('planner_toggle_insights'),
                icon: AppIcons.pieChartOutline,
                label: 'Insights',
                active: _insightsOpen,
                trailingIcon: _insightsOpen
                    ? AppIcons.keyboardArrowUp
                    : AppIcons.keyboardArrowDown,
                onTap: () {
                  AscentHaptics.selectionClick();
                  setState(() => _insightsOpen = !_insightsOpen);
                },
              ),
              const SizedBox(width: 8),
              _GlancePill(
                icon: AppIcons.waterDrop,
                label: '$waterL/$goalL L',
                tint: t.water,
                onTap: () => context.push('/hydration'),
              ),
              if (snap.carryOver.isNotEmpty ||
                  _overlappingTasksToday().isNotEmpty) ...[
                const SizedBox(width: 8),
                _GlancePill(
                  key: const ValueKey('planner_auto_balance_btn'),
                  icon: AppIcons.autoAwesome,
                  label: _overlappingTasksToday().isNotEmpty
                      ? 'Fix overlaps'
                      : 'Balance',
                  tint: _overlappingTasksToday().isNotEmpty
                      ? t.warning
                      : t.action,
                  onTap: _autoBalanceDay,
                ),
              ],
              if (snap.carryOver.isNotEmpty) ...[
                const SizedBox(width: 8),
                _GlancePill(
                  icon: AppIcons.history,
                  label: '${snap.carryOver.length} open',
                  tint: t.warning,
                  active: _carryOpen,
                  onTap: () {
                    AscentHaptics.selectionClick();
                    setState(() => _carryOpen = !_carryOpen);
                  },
                ),
              ],
            ],
          ),
        ),

        // Serene Evening Shutdown Ritual strip (after 7 pm, today only, if open items remain).
        Builder(
          builder: (_) {
            final isToday =
                snap.day.year == widget.now.year &&
                snap.day.month == widget.now.month &&
                snap.day.day == widget.now.day;
            final openToday = snap.schedule.busyBlocks
                .where((b) => b.kind == BusyKind.task && b.taskId != null)
                .toList();
            if (!isToday ||
                _isShutdownDismissed(snap.day) ||
                widget.now.hour < 19 ||
                openToday.isEmpty) {
              return const SizedBox.shrink();
            }
            return FutureBuilder<int>(
              future: () async {
                final db = ref.read(databaseProvider);
                final dayStart = DateTime(
                  snap.day.year,
                  snap.day.month,
                  snap.day.day,
                );
                final dayEnd = dayStart.add(const Duration(days: 1));
                final doneRows =
                    await (db.select(db.taskTable)..where(
                          (tb) =>
                              tb.isArchived.equals(false) &
                              tb.actualCompletedDate.isBiggerOrEqualValue(
                                dayStart,
                              ) &
                              tb.actualCompletedDate.isSmallerThanValue(dayEnd),
                        ))
                        .get();
                return doneRows.length;
              }(),
              builder: (_, snapDone) => EveningShutdownStrip(
                completedToday: snapDone.data ?? 0,
                openCount: openToday.length,
                onMoveToTomorrow: () => _moveOpenToTomorrow(openToday),
                onDismiss: () => _dismissShutdown(snap.day),
              ),
            );
          },
        ),

        // On-demand rich Analytics drawer (Ring + Energy Curve w/ Now dot + Fuel strip)
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 220),
          crossFadeState: _insightsOpen
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: dark ? t.separator : CalmBluePalette.homeCardEdge,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TimeMixRing(balance: snap.balance, size: 88, expanded: true),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: t.separator),
                  const SizedBox(height: 10),
                  EnergyCurveRibbon(
                    peak: snap.prefs.energyPeak,
                    wakeMinute: snap.prefs.wakeMinute,
                    sleepMinute: snap.prefs.sleepMinute,
                    nowMinute: nowMin,
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: t.separator),
                  const SizedBox(height: 10),
                  FuelAnchorStrip(
                    meals: snap.meals,
                    waterMl: snap.waterMl,
                    waterGoalMl: snap.waterGoalMl,
                    onTapMeal: (slot) => showMealEditorSheet(
                      context,
                      dateKey: dateKey,
                      slot: slot,
                    ),
                    onTapWater: () => context.push('/hydration'),
                  ),
                ],
              ),
            ),
          ),
        ),

        // On-demand Carry-Over tray from previous days
        if (_carryOpen && snap.carryOver.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: t.actionTint.withValues(alpha: dark ? 0.55 : 0.72),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: t.action.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final task in snap.carryOver.take(4))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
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
            ),
          ),
        ],

        // Real visual timeline starts IMMEDIATELY above the fold!
        ..._buildTimelineWidgets(),
      ],
    );
  }
}

class _GlancePill extends StatelessWidget {
  const _GlancePill({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.tint,
    this.active = false,
    this.trailingIcon,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? tint;
  final bool active;
  final IconData? trailingIcon;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = tint ?? t.action;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: active
                ? color.withValues(alpha: dark ? 0.24 : 0.14)
                : t.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: active
                  ? color.withValues(alpha: 0.55)
                  : dark
                  ? t.separator
                  : CalmBluePalette.homeCardEdge,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(
                label,
                style: AscentTextStyles.tabular(AscentTextStyles.caption)
                    .copyWith(
                      color: active ? color : t.label,
                      fontWeight: FontWeight.w600,
                    ),
              ),
              if (trailingIcon != null) ...[
                const SizedBox(width: 3),
                Icon(trailingIcon, size: 15, color: t.labelSecondary),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
