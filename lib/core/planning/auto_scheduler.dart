import 'package:flutter/foundation.dart';

import 'day_scheduler.dart';
import 'energy_curve.dart';
import 'planner_models.dart';

/// Candidate slot proposed by [suggestBestSlot].
@immutable
class SlotSuggestion {
  const SlotSuggestion({
    required this.startMinute,
    required this.endMinute,
    required this.energyScore,
  });

  final int startMinute;
  final int endMinute;
  final double energyScore;
}

/// Finds the highest-scoring conflict-free slot on a day for a block of
/// [durationMinutes], respecting [prefs.bufferMinutes], locked blocks, meals,
/// and the user's circadian [EnergyPeak].
SlotSuggestion? suggestBestSlot({
  required int durationMinutes,
  required List<BusyBlock> busyBlocks,
  required List<MealSlotPlan> meals,
  required PlannerPrefs prefs,
  int earliestMinute = 0,
  bool preferHighEnergy = true,
}) {
  final dur = durationMinutes < 10 ? 15 : durationMinutes;
  final buf = prefs.bufferMinutes;
  final startFloor = earliestMinute > prefs.wakeMinute
      ? earliestMinute
      : prefs.wakeMinute;
  final endCeil = prefs.sleepMinute;
  if (startFloor + dur > endCeil) return null;

  final occupied = <(int, int)>[];
  for (final b in busyBlocks) {
    final s = b.start.hour * 60 + b.start.minute - buf;
    final e = b.end.hour * 60 + b.end.minute + buf;
    occupied.add((s, e));
  }
  for (final m in meals) {
    if (!m.enabled || !prefs.enabledMeals.contains(m.kind)) continue;
    occupied.add((
      m.effectiveMinute - buf,
      m.effectiveMinute + m.effectiveDuration + buf,
    ));
  }

  SlotSuggestion? best;
  double bestScore = -999.0;

  // Step on crisp 15-minute boundaries.
  final firstTick = ((startFloor + 14) ~/ 15) * 15;
  for (var cand = firstTick; cand + dur <= endCeil; cand += 15) {
    final candEnd = cand + dur;
    final hits = occupied.any((o) => cand < o.$2 && candEnd > o.$1);
    if (hits) continue;

    final energy = energyScoreAt(
      minuteOfDay: cand + dur ~/ 2,
      peak: prefs.energyPeak,
      wakeMinute: prefs.wakeMinute,
      sleepMinute: prefs.sleepMinute,
    );
    // Slight preference for earlier free slots when scores are similar.
    final earlyBonus =
        1.0 - ((cand - firstTick) / (endCeil - firstTick + 1)).clamp(0.0, 1.0);
    final score = preferHighEnergy
        ? energy * 1.4 + earlyBonus * 0.25
        : (1.0 - energy) * 0.6 + earlyBonus * 0.8;

    if (score > bestScore) {
      bestScore = score;
      best = SlotSuggestion(
        startMinute: cand,
        endMinute: candEnd,
        energyScore: energy,
      );
    }
  }
  return best;
}

/// Computes new start times when shifting movable open blocks forward by
/// [shiftMinutes] (e.g. `+15m`, `+30m`, `+60m`), automatically hopping over
/// locked blocks (like Care doses). Returns map of `taskId -> newStart`.
Map<int, DateTime> computeSmartShift({
  required List<BusyBlock> blocks,
  required int shiftMinutes,
  required DateTime fromTime,
  int bufferMinutes = 5,
  int maxMinuteOfDay = 23 * 60 + 45,
}) {
  final locked = blocks
      .where((b) => b.kind == BusyKind.care)
      .map((b) => (b.start, b.end))
      .toList();
  final movable =
      blocks
          .where(
            (b) =>
                b.kind == BusyKind.task &&
                b.taskId != null &&
                !b.end.isBefore(fromTime),
          )
          .toList()
        ..sort((a, b) => a.start.compareTo(b.start));

  final out = <int, DateTime>{};
  final placed = <(DateTime, DateTime)>[...locked];
  final dayStart = DateTime(fromTime.year, fromTime.month, fromTime.day);
  final dayCap = dayStart.add(Duration(minutes: maxMinuteOfDay));

  for (final b in movable) {
    final dur = Duration(minutes: b.minutes < 5 ? 15 : b.minutes);
    var cand = b.start.add(Duration(minutes: shiftMinutes));
    if (cand.isBefore(fromTime)) {
      cand = fromTime;
    }

    // Hop cleanly over any locked Care dose or already-shifted task.
    var guard = 0;
    while (guard < 24) {
      final candEnd = cand.add(dur);
      final hit = placed.where(
        (p) =>
            cand.isBefore(p.$2.add(Duration(minutes: bufferMinutes))) &&
            candEnd.isAfter(p.$1.subtract(Duration(minutes: bufferMinutes))),
      );
      if (hit.isEmpty) break;
      final latestEnd = hit
          .map((p) => p.$2)
          .reduce((a, c) => a.isAfter(c) ? a : c);
      cand = latestEnd.add(Duration(minutes: bufferMinutes));
      guard++;
    }

    if (cand.add(dur).isAfter(dayCap)) {
      cand = dayCap.subtract(dur);
    }
    if (!cand.isBefore(dayStart)) {
      out[b.taskId!] = cand;
      placed.add((cand, cand.add(dur)));
    }
  }
  return out;
}

/// Pure **Auto-Balance** planner: packs unscheduled / carry-over tasks (and any
/// colliding task blocks) into conflict-free, energy-matched slots around
/// locked Care doses and meals. Returns `taskId -> newStart`.
Map<int, DateTime> computeAutoBalancePlan({
  required DateTime day,
  required List<BusyBlock> existingBlocks,
  required List<({int id, String title, int minutes})> pendingTasks,
  required List<MealSlotPlan> meals,
  required PlannerPrefs prefs,
  int earliestMinute = 0,
}) {
  final dayStart = DateTime(day.year, day.month, day.day);
  final placed = <BusyBlock>[...existingBlocks];
  final out = <int, DateTime>{};

  // Sort longer deep-work blocks first so they claim peak energy windows.
  final ordered = [...pendingTasks]
    ..sort((a, b) => b.minutes.compareTo(a.minutes));

  for (final task in ordered) {
    final dur = task.minutes < 10 ? 30 : task.minutes;
    final slot = suggestBestSlot(
      durationMinutes: dur,
      busyBlocks: placed,
      meals: meals,
      prefs: prefs,
      earliestMinute: earliestMinute,
      preferHighEnergy: dur >= 40,
    );
    if (slot == null) continue;
    final start = dayStart.add(Duration(minutes: slot.startMinute));
    final end = start.add(Duration(minutes: dur));
    out[task.id] = start;
    placed.add(
      BusyBlock(
        id: 'balanced_${task.id}',
        title: task.title,
        start: start,
        end: end,
        kind: BusyKind.task,
        taskId: task.id,
      ),
    );
  }
  return out;
}
