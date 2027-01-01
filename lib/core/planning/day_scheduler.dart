import 'package:flutter/foundation.dart';

/// What occupies a block of time on a day.
enum BusyKind { task, care, reminder, quiet }

/// One occupied interval on the user's day.
@immutable
class BusyBlock {
  const BusyBlock({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    required this.kind,
    this.taskId,
  });

  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final BusyKind kind;

  /// Populated when this block comes from a `Task` row so editing that task
  /// never flags a false conflict against itself.
  final int? taskId;

  int get minutes {
    final m = end.difference(start).inMinutes;
    return m < 0 ? 0 : m;
  }

  bool overlaps(DateTime otherStart, DateTime otherEnd) =>
      start.isBefore(otherEnd) && end.isAfter(otherStart);
}

/// A free interval between busy blocks on the day.
@immutable
class FreeGap {
  const FreeGap({required this.start, required this.end});
  final DateTime start;
  final DateTime end;

  int get minutes => end.difference(start).inMinutes;
}

/// Pure, offline schedule analyzer for a single day.
///
/// Powers conflict detection, remaining-time load meters, free-gap display,
/// and smart slot suggestions across `PlanPadScreen` and `AddActivityScreen`.
@immutable
class DayScheduleAnalysis {
  const DayScheduleAnalysis({
    required this.day,
    required this.windowStart,
    required this.windowEnd,
    required this.busyBlocks,
  });

  final DateTime day;
  final DateTime windowStart;
  final DateTime windowEnd;

  /// Sorted chronologically by `start`.
  final List<BusyBlock> busyBlocks;

  /// Total minutes in the waking/remaining planning window.
  int get availableMinutes {
    final m = windowEnd.difference(windowStart).inMinutes;
    return m < 0 ? 0 : m;
  }

  /// Total scheduled non-quiet minutes inside the day's planning window
  /// (merges overlapping intervals so concurrent items aren't double-counted).
  int get plannedMinutes {
    final active =
        busyBlocks
            .where(
              (b) => b.kind != BusyKind.quiet && b.end.isAfter(windowStart),
            )
            .map(
              (b) => (
                b.start.isBefore(windowStart) ? windowStart : b.start,
                b.end.isAfter(windowEnd) ? windowEnd : b.end,
              ),
            )
            .where((p) => p.$2.isAfter(p.$1))
            .toList()
          ..sort((a, b) => a.$1.compareTo(b.$1));
    if (active.isEmpty) return 0;
    var total = 0;
    var curStart = active.first.$1;
    var curEnd = active.first.$2;
    for (final seg in active.skip(1)) {
      if (!seg.$1.isAfter(curEnd)) {
        if (seg.$2.isAfter(curEnd)) curEnd = seg.$2;
      } else {
        total += curEnd.difference(curStart).inMinutes;
        curStart = seg.$1;
        curEnd = seg.$2;
      }
    }
    total += curEnd.difference(curStart).inMinutes;
    return total;
  }

  /// Unscheduled minutes remaining inside the day window.
  int get freeMinutes {
    final left = availableMinutes - plannedMinutes;
    return left < 0 ? 0 : left;
  }

  /// Minutes scheduled beyond the day's available window.
  int get overloadedMinutes {
    final over = plannedMinutes - availableMinutes;
    return over < 0 ? 0 : over;
  }

  /// Fraction of the planning window already committed (`0.0..1.0`).
  double get loadFraction => availableMinutes <= 0
      ? 0
      : (plannedMinutes / availableMinutes).clamp(0.0, 1.0);

  /// Every busy block overlapping `[start, end)`, optionally ignoring one
  /// [excludeTaskId] (e.g. when editing an existing task).
  List<BusyBlock> conflictsWith(
    DateTime start,
    DateTime end, {
    int? excludeTaskId,
  }) => [
    for (final b in busyBlocks)
      if ((excludeTaskId == null || b.taskId != excludeTaskId) &&
          b.overlaps(start, end))
        b,
  ];

  /// Quiet free intervals of at least [minGapMinutes] inside the planning window.
  List<FreeGap> freeGaps({int minGapMinutes = 20}) {
    if (!windowEnd.isAfter(windowStart)) return const [];
    final sorted =
        busyBlocks
            .where(
              (b) => b.end.isAfter(windowStart) && b.start.isBefore(windowEnd),
            )
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));
    final gaps = <FreeGap>[];
    var cursor = windowStart;
    for (final b in sorted) {
      if (b.start.isAfter(cursor)) {
        final gap = FreeGap(start: cursor, end: b.start);
        if (gap.minutes >= minGapMinutes) gaps.add(gap);
      }
      if (b.end.isAfter(cursor)) cursor = b.end;
    }
    if (windowEnd.isAfter(cursor)) {
      final gap = FreeGap(start: cursor, end: windowEnd);
      if (gap.minutes >= minGapMinutes) gaps.add(gap);
    }
    return gaps;
  }

  /// Finds the earliest conflict-free slot of [durationMinutes] on or after
  /// [after] (rounded up to the next 15-minute boundary). Returns `null` when
  /// the day has no open slot big enough.
  DateTime? nextFreeSlot(
    int durationMinutes, {
    DateTime? after,
    int? excludeTaskId,
    int stepMinutes = 15,
  }) {
    final dur = Duration(minutes: durationMinutes < 5 ? 5 : durationMinutes);
    var start = after != null && after.isAfter(windowStart)
        ? after
        : windowStart;
    final mod = start.minute % stepMinutes;
    if (mod != 0 || start.second != 0) {
      final add = stepMinutes - mod;
      start = DateTime(
        start.year,
        start.month,
        start.day,
        start.hour,
        start.minute + add,
      );
    }
    final active =
        busyBlocks
            .where(
              (b) =>
                  (excludeTaskId == null || b.taskId != excludeTaskId) &&
                  b.end.isAfter(start),
            )
            .toList()
          ..sort((a, b) => a.start.compareTo(b.start));

    var candidate = start;
    while (!candidate.add(dur).isAfter(windowEnd)) {
      final end = candidate.add(dur);
      BusyBlock? hit;
      for (final b in active) {
        if (b.overlaps(candidate, end)) {
          hit = b;
          break;
        }
      }
      if (hit == null) return candidate;
      // Jump cleanly past the blocking item, rounded to the next step.
      candidate = hit.end;
      final rem = candidate.minute % stepMinutes;
      if (rem != 0 || candidate.second != 0) {
        candidate = DateTime(
          candidate.year,
          candidate.month,
          candidate.day,
          candidate.hour,
          candidate.minute + (stepMinutes - rem),
        );
      }
    }
    return null;
  }

  /// Builds a clean analysis for [day] using waking hours `dayStartHour..dayEndHour`
  /// (clamped forward to [now] when [day] is today).
  factory DayScheduleAnalysis.build({
    required DateTime day,
    required DateTime now,
    required List<BusyBlock> blocks,
    int dayStartHour = 7,
    int dayEndHour = 22,
    int dayEndMinute = 30,
  }) {
    final d = DateTime(day.year, day.month, day.day);
    final today = DateTime(now.year, now.month, now.day);
    var start = DateTime(d.year, d.month, d.day, dayStartHour);
    final end = DateTime(d.year, d.month, d.day, dayEndHour, dayEndMinute);
    if (d == today && now.isAfter(start)) {
      start = DateTime(now.year, now.month, now.day, now.hour, now.minute);
      if (start.isAfter(end)) start = end;
    }
    final sorted = [...blocks]..sort((a, b) => a.start.compareTo(b.start));
    return DayScheduleAnalysis(
      day: d,
      windowStart: start,
      windowEnd: end,
      busyBlocks: sorted,
    );
  }
}

/// Formats minutes concisely: `45m`, `2h`, `2h 15m`.
String formatMinutesShort(int minutes) {
  if (minutes <= 0) return '0m';
  if (minutes < 60) return '${minutes}m';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}
