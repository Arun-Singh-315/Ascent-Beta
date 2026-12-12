import 'buddy_plans.dart';
import 'plan_days.dart';

/// How a day of a plan went, for the strip of days.
enum DayMark { done, partly, missed, off, today, ahead }

/// A plan's progress, worked out from its kept days and today. Only the
/// numbers that mean something: how today is going, the streak, how much
/// gets done, and what tends to slip.
class PlanProgress {
  const PlanProgress({
    required this.todayDone,
    required this.todayTotal,
    required this.streak,
    required this.keptDays,
    required this.countedDays,
    required this.doneSteps,
    required this.allSteps,
    required this.strip,
    this.slips,
    this.dayNumber,
    this.totalDays,
  });

  final int todayDone, todayTotal;

  /// Running days in a row with every step done (days off don't break it;
  /// today counts once it's all done).
  final int streak;

  /// Days with every step done, out of the days that have been lived.
  final int keptDays, countedDays;

  /// Steps done, out of all steps of the days lived (today included).
  final int doneSteps, allSteps;

  /// The last running days (up to 14), oldest first, then today and the
  /// next few.
  final List<(DateTime, DayMark)> strip;

  /// The step that slips most, and how often, when one does (2+ times).
  final (String, int)? slips;

  /// "Day 6 of 30" for a plan of many days.
  final int? dayNumber, totalDays;

  /// Share of steps done, or null before anything was planned.
  double? get share => allSteps == 0 ? null : doneSteps / allSteps;
}

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

/// [plan]'s progress on [now]'s day.
PlanProgress planProgress(LivePlan plan, DateTime now) {
  final today = _d(now);
  final recipe = plan.recipe;
  final history = plan.history;
  final byDay = {for (final (d, t) in history) _d(d): t};
  final todayLive = recipe == null || plan.liveDay == ymdOf(today);
  final todayDone = todayLive ? plan.done : 0;
  final todayTotal = todayLive ? plan.total : 0;

  // Lived days: the kept tallies, plus today.
  var kept = 0, counted = 0, done = 0, all = 0;
  final missed = <String, int>{};
  for (final (_, t) in history) {
    if (t.total == 0) continue;
    counted++;
    if (t.done >= t.total) kept++;
    done += t.done;
    all += t.total;
    for (final m in t.missed) {
      missed[m] = (missed[m] ?? 0) + 1;
    }
  }
  done += todayDone;
  all += todayTotal;
  if (todayTotal > 0 && todayDone >= todayTotal) {
    kept++;
    counted++;
  }

  // The streak: back from today over running days; days off are skipped.
  var streak = 0;
  if (recipe != null) {
    if (todayTotal > 0 && todayDone >= todayTotal) streak++;
    for (
      var d = today.subtract(const Duration(days: 1));
      !d.isBefore(_d(recipe.from));
      d = DateTime(d.year, d.month, d.day - 1)
    ) {
      final t = byDay[d];
      if (t == null || t.total == 0) {
        // A day it didn't run, or a day off: neither counts nor breaks.
        if (recipe.weekdays.isNotEmpty &&
            !recipe.weekdays.contains(d.weekday)) {
          continue;
        }
        if (recipe.skip.contains(ymdOf(d))) continue;
        if (t == null) break;
        continue;
      }
      if (t.done < t.total) break;
      streak++;
    }
  } else if (todayTotal > 0 && todayDone >= todayTotal) {
    streak = 1;
  }

  // The strip.
  final strip = <(DateTime, DayMark)>[];
  if (recipe != null) {
    final past = <(DateTime, DayMark)>[];
    for (
      var d = today.subtract(const Duration(days: 1));
      !d.isBefore(_d(recipe.from)) && past.length < 14;
      d = DateTime(d.year, d.month, d.day - 1)
    ) {
      if (recipe.weekdays.isNotEmpty && !recipe.weekdays.contains(d.weekday)) {
        continue;
      }
      final t = byDay[d];
      past.add((
        d,
        recipe.skip.contains(ymdOf(d))
            ? DayMark.off
            : t == null || t.total == 0
            ? DayMark.missed
            : t.done >= t.total
            ? DayMark.done
            : t.done > 0
            ? DayMark.partly
            : DayMark.missed,
      ));
    }
    strip.addAll(past.reversed);
    if (recipe.runsOn(today) ||
        (recipe.skip.contains(ymdOf(today)) &&
            !today.isAfter(recipe.lastDay))) {
      strip.add((
        today,
        recipe.skip.contains(ymdOf(today))
            ? DayMark.off
            : todayTotal > 0 && todayDone >= todayTotal
            ? DayMark.done
            : DayMark.today,
      ));
    }
    var ahead = 0;
    for (
      var d = today.add(const Duration(days: 1));
      !d.isAfter(recipe.lastDay) && ahead < 6;
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      if (!recipe.runsOn(d)) continue;
      strip.add((d, DayMark.ahead));
      ahead++;
    }
  }

  (String, int)? slips;
  for (final e in missed.entries) {
    if (e.value >= 2 && (slips == null || e.value > slips.$2)) {
      slips = (e.key, e.value);
    }
  }

  return PlanProgress(
    todayDone: todayDone,
    todayTotal: todayTotal,
    streak: streak,
    keptDays: kept,
    countedDays: counted,
    doneSteps: done,
    allSteps: all,
    strip: strip,
    slips: slips,
    dayNumber: recipe?.dayNumber(today).clamp(1, recipe.totalDays),
    totalDays: recipe?.totalDays,
  );
}
