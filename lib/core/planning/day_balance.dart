import 'package:flutter/foundation.dart';

import 'day_scheduler.dart';
import 'energy_curve.dart';
import 'planner_models.dart';

/// Semantic category for visual horizon bars and the Time-Mix Donut Ring.
enum HorizonCategory { focus, care, meals, errands, free }

/// Overall day pacing status driven by committed minutes vs user's [DayStyle].
enum DayLoadState {
  light('Light'),
  balanced('Balanced'),
  busy('Full'),
  overloaded('Overloaded');

  const DayLoadState(this.label);
  final String label;
}

/// One proportional slice along the horizontal stacked Day Horizon Bar.
@immutable
class HorizonSlice {
  const HorizonSlice({
    required this.startMinute,
    required this.endMinute,
    required this.category,
    this.title,
    this.blockId,
  });

  final int startMinute;
  final int endMinute;
  final HorizonCategory category;
  final String? title;
  final String? blockId;

  int get minutes => (endMinute - startMinute).clamp(0, 24 * 60);
}

/// Complete computed analytics backing all Planning v2 graphs and coaching copy.
@immutable
class DayBalanceSummary {
  const DayBalanceSummary({
    required this.wakeMinute,
    required this.sleepMinute,
    required this.focusMinutes,
    required this.careMinutes,
    required this.mealMinutes,
    required this.errandMinutes,
    required this.freeMinutes,
    required this.targetMinutes,
    required this.loadState,
    required this.horizonSlices,
    required this.peakWindow,
    required this.coachingLine,
  });

  final int wakeMinute;
  final int sleepMinute;
  final int focusMinutes;
  final int careMinutes;
  final int mealMinutes;
  final int errandMinutes;
  final int freeMinutes;
  final int targetMinutes;
  final DayLoadState loadState;
  final List<HorizonSlice> horizonSlices;
  final EnergyWindow peakWindow;
  final String coachingLine;

  int get bookedMinutes =>
      focusMinutes + careMinutes + mealMinutes + errandMinutes;
  int get windowMinutes => (sleepMinute - wakeMinute).clamp(1, 24 * 60);

  /// Load relative to the user's chosen [DayStyle] ceiling (`0.0..1.5`).
  double get loadRatio => targetMinutes <= 0
      ? 0.0
      : (bookedMinutes / targetMinutes).clamp(0.0, 1.5);

  double get bookedPercent =>
      (bookedMinutes / windowMinutes * 100).clamp(0.0, 100.0);

  /// Pure computation from live schedule blocks, planned meals, and [prefs].
  static DayBalanceSummary compute({
    required DateTime day,
    required List<BusyBlock> blocks,
    required List<MealSlotPlan> meals,
    required PlannerPrefs prefs,
  }) {
    final wake = prefs.wakeMinute;
    final sleep = prefs.sleepMinute;

    int toMin(DateTime dt) => dt.hour * 60 + dt.minute;

    final rawSlices = <HorizonSlice>[];
    var focus = 0;
    var care = 0;
    var mealMin = 0;
    var errand = 0;

    for (final b in blocks) {
      if (b.kind == BusyKind.quiet) continue;
      final s = toMin(b.start).clamp(wake, sleep);
      final e = toMin(b.end).clamp(wake, sleep);
      if (e <= s) continue;
      final dur = e - s;
      final HorizonCategory cat;
      switch (b.kind) {
        case BusyKind.care:
          cat = HorizonCategory.care;
          care += dur;
        case BusyKind.reminder:
          cat = HorizonCategory.errands;
          errand += dur;
        case BusyKind.task:
          // Longer blocks (`>= 40m`) count as focus; quick items as errands.
          if (dur >= 40) {
            cat = HorizonCategory.focus;
            focus += dur;
          } else {
            cat = HorizonCategory.errands;
            errand += dur;
          }
        case BusyKind.quiet:
          continue;
      }
      rawSlices.add(
        HorizonSlice(
          startMinute: s,
          endMinute: e,
          category: cat,
          title: b.title,
          blockId: b.id,
        ),
      );
    }

    for (final m in meals) {
      if (!m.enabled || !prefs.enabledMeals.contains(m.kind)) continue;
      final s = m.effectiveMinute.clamp(wake, sleep);
      final e = (m.effectiveMinute + m.effectiveDuration).clamp(wake, sleep);
      if (e <= s) continue;
      mealMin += (e - s);
      rawSlices.add(
        HorizonSlice(
          startMinute: s,
          endMinute: e,
          category: HorizonCategory.meals,
          title: m.isPlanned ? m.title : m.kind.label,
          blockId: 'meal:${m.kind.name}',
        ),
      );
    }

    // Build sorted non-overlapping horizon slices with explicit free segments.
    rawSlices.sort((a, b) => a.startMinute.compareTo(b.startMinute));
    final timeline = <HorizonSlice>[];
    var cursor = wake;
    for (final sl in rawSlices) {
      if (sl.startMinute > cursor) {
        timeline.add(
          HorizonSlice(
            startMinute: cursor,
            endMinute: sl.startMinute,
            category: HorizonCategory.free,
          ),
        );
      }
      final clampedStart = sl.startMinute < cursor ? cursor : sl.startMinute;
      if (sl.endMinute > clampedStart) {
        timeline.add(
          HorizonSlice(
            startMinute: clampedStart,
            endMinute: sl.endMinute,
            category: sl.category,
            title: sl.title,
            blockId: sl.blockId,
          ),
        );
        cursor = sl.endMinute;
      }
    }
    if (cursor < sleep) {
      timeline.add(
        HorizonSlice(
          startMinute: cursor,
          endMinute: sleep,
          category: HorizonCategory.free,
        ),
      );
    }

    final totalBookedSpan = timeline
        .where((s) => s.category != HorizonCategory.free)
        .fold<int>(0, (sum, s) => sum + s.minutes);
    final free = ((sleep - wake) - totalBookedSpan).clamp(0, sleep - wake);
    final target = prefs.dayStyle.targetBookedMinutes;
    final workLoad = focus + errand;

    final DayLoadState state;
    if (workLoad > target + 45) {
      state = DayLoadState.overloaded;
    } else if (workLoad > (target * 0.85).round()) {
      state = DayLoadState.busy;
    } else if (workLoad >= (target * 0.30).round()) {
      state = DayLoadState.balanced;
    } else {
      state = DayLoadState.light;
    }

    final peak = peakEnergyWindow(
      peak: prefs.energyPeak,
      wakeMinute: wake,
      sleepMinute: sleep,
    );

    final String coach;
    if (state == DayLoadState.overloaded) {
      final over = workLoad - target;
      coach =
          'Over your ${prefs.dayStyle.label.toLowerCase()} target by ${formatDurationCompact(over)} — move one item to tomorrow.';
    } else if (state == DayLoadState.busy) {
      coach =
          'Near capacity. Keep your ${prefs.bufferMinutes}m buffers protected.';
    } else if (focus == 0 && errand == 0) {
      coach =
          'Wide open day — peak energy is ${peak.label}. Slot one anchor first.';
    } else if (mealMin == 0 && prefs.enabledMeals.isNotEmpty) {
      coach = 'Add meal anchors so focus blocks do not crowd out your fuel.';
    } else {
      coach =
          'Well paced · ${formatDurationCompact(free)} open · peak focus ${peak.label}.';
    }

    return DayBalanceSummary(
      wakeMinute: wake,
      sleepMinute: sleep,
      focusMinutes: focus,
      careMinutes: care,
      mealMinutes: mealMin,
      errandMinutes: errand,
      freeMinutes: free,
      targetMinutes: target,
      loadState: state,
      horizonSlices: timeline,
      peakWindow: peak,
      coachingLine: coach,
    );
  }
}
