import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'buddy_plans.dart';

/// How your plans with Buddy have gone lately: kept, a streak of days, your
/// best time of day, and what tends to be left undone. Buddy uses it to
/// speak to you personally, and Home shows it among its live facts.
@immutable
class PlanRecord {
  const PlanRecord({
    this.plans = 0,
    this.kept = 0,
    this.stepsDone = 0,
    this.steps = 0,
    this.streak = 0,
    this.bestWindow,
    this.oftenUndone,
  });

  /// Finished plans looked at, and how many had (almost) everything done.
  final int plans, kept;
  final int stepsDone, steps;

  /// Days in a row, up to yesterday or today, with a plan kept.
  final int streak;

  /// "mornings", "afternoons" or "evenings": where most gets done.
  final String? bestWindow;

  /// A step left undone in two or more plans.
  final String? oftenUndone;

  bool get isEmpty => plans == 0;
  int get rate => steps == 0 ? 0 : (stepsDone * 100 / steps).round();

  /// Short, personal lines about the record, most encouraging first.
  List<String> get lines => [
    if (streak >= 2) '$streak days in a row you kept your plan',
    if (plans > 0) 'You kept $kept of your last $plans plans',
    if (steps > 0) '$rate% of planned steps done',
    if (bestWindow != null) 'You get the most done in the $bestWindow',
    if (oftenUndone != null) '$oftenUndone often slips: plan it earlier?',
  ];
}

String _window(DateTime at) => at.hour < 12
    ? 'mornings'
    : at.hour < 17
    ? 'afternoons'
    : 'evenings';

/// The record from [plans] (finished ones) as of [now]. Pure.
PlanRecord planRecord(List<LivePlan> plans, DateTime now) {
  final done = [
    for (final p in plans)
      if (p.total > 0 && p.endsAt.isBefore(now)) p,
  ];
  if (done.isEmpty) return const PlanRecord();
  bool keptPlan(LivePlan p) => p.done * 4 >= p.total * 3;
  final kept = done.where(keptPlan).length;
  var stepsDone = 0, steps = 0;
  final byWindow = <String, (int, int)>{};
  final undone = <String, int>{};
  for (final p in done) {
    for (final s in p.steps) {
      steps++;
      if (s.done) stepsDone++;
      if (s.at != null) {
        final w = _window(s.at!);
        final (d, n) = byWindow[w] ?? (0, 0);
        byWindow[w] = (d + (s.done ? 1 : 0), n + 1);
      }
      if (!s.done) {
        final k = s.title.trim();
        undone[k] = (undone[k] ?? 0) + 1;
      }
    }
  }
  String? best;
  var bestRate = -1.0;
  for (final e in byWindow.entries) {
    if (e.value.$2 < 3) continue;
    final r = e.value.$1 / e.value.$2;
    if (r > bestRate) {
      bestRate = r;
      best = e.key;
    }
  }
  final slips = undone.entries.where((e) => e.value >= 2).toList()
    ..sort((a, b) => b.value.compareTo(a.value));

  // Streak: consecutive days back from today (or yesterday) with a kept plan.
  final keptDays = {
    for (final p in done)
      if (keptPlan(p))
        DateTime(p.row.startsAt.year, p.row.startsAt.month, p.row.startsAt.day),
  };
  var day = DateTime(now.year, now.month, now.day);
  if (!keptDays.contains(day)) day = day.subtract(const Duration(days: 1));
  var streak = 0;
  while (keptDays.contains(day)) {
    streak++;
    day = DateTime(day.year, day.month, day.day - 1);
  }
  return PlanRecord(
    plans: done.length,
    kept: kept,
    stepsDone: stepsDone,
    steps: steps,
    streak: streak,
    bestWindow: best,
    oftenUndone: slips.isEmpty ? null : slips.first.key,
  );
}

/// The record over the last two weeks, read from the phone.
final planRecordProvider = FutureProvider.autoDispose<PlanRecord>((ref) async {
  final store = ref.watch(buddyPlansProvider);
  final now = DateTime.now();
  final rows = await store.between(now.subtract(const Duration(days: 14)), now);
  return planRecord([for (final r in rows) await store.live(r)], now);
});
