/// Calm ways to read many medicines at once: a moment says "Heart · 3"
/// instead of listing three pills, and only what needs a hand (running
/// low, a course ending) is raised. Pure, so it is cheap to check.
library;

import 'dart:convert';

import '../database/app_database.dart';

/// "Heart · 3 · Vitamin D3": medicines of the same care plan fold into its
/// name and a count (one alone keeps its own name); the rest by name; more
/// than [max] parts end in "+N".
String momentSummary(
  List<Medicine> meds,
  String? Function(Medicine) planOf, {
  int max = 3,
}) {
  final byPlan = <String, List<Medicine>>{};
  final loose = <Medicine>[];
  for (final m in meds) {
    final plan = planOf(m)?.trim();
    if (plan == null || plan.isEmpty) {
      loose.add(m);
    } else {
      (byPlan[plan] ??= []).add(m);
    }
  }
  final parts = <String>[
    for (final e in byPlan.entries)
      e.value.length == 1
          ? e.value.single.name
          : '${e.key} · ${e.value.length}',
    for (final m in loose) m.name,
  ];
  if (parts.length <= max) return parts.join(' · ');
  return '${parts.take(max).join(' · ')} · +${parts.length - max}';
}

/// How many doses [m] takes a day (on average, for every-few-days ones).
double dosesPerDay(Medicine m) {
  var times = 1;
  try {
    times = (jsonDecode(m.scheduledTimes) as List).length;
  } catch (_) {}
  if (times < 1) times = 1;
  return times * m.unitsPerDose / (m.everyDays < 1 ? 1 : m.everyDays);
}

/// Whole days [m]'s stock lasts, or null when its stock isn't tracked.
int? daysLeft(Medicine m) {
  final stock = m.stockCount;
  if (stock == null) return null;
  final perDay = dosesPerDay(m);
  return perDay <= 0 ? null : (stock / perDay).floor();
}

/// The last day of [m]'s course, or null when it has no end.
DateTime? lastDay(Medicine m) {
  if (m.durationDays <= 0) return null;
  final s = m.startDate;
  return DateTime(s.year, s.month, s.day + m.durationDays - 1);
}

/// Active medicines whose stock runs out within [within] days, soonest
/// first, and only while the course still needs them.
List<(Medicine, int)> runningLow(
  List<Medicine> meds,
  DateTime now, {
  int within = 5,
}) {
  final today = DateTime(now.year, now.month, now.day);
  return [
    for (final m in meds)
      if (m.isActive)
        if (daysLeft(m) case final left? when left <= within)
          if (lastDay(m) == null || lastDay(m)!.difference(today).inDays > left)
            (m, left),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
}

/// Active medicines whose course ends within [within] days (today
/// included), soonest first.
List<(Medicine, DateTime)> endingSoon(
  List<Medicine> meds,
  DateTime now, {
  int within = 3,
}) {
  final today = DateTime(now.year, now.month, now.day);
  return [
    for (final m in meds)
      if (m.isActive)
        if (lastDay(m) case final end?
            when !end.isBefore(today) && end.difference(today).inDays <= within)
          (m, end),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
}

/// Whether [m] has a dose on any of the [days] days from [now]'s.
bool takenWithin(Medicine m, DateTime now, {int days = 1}) {
  if (!m.isActive) return false;
  final every = m.everyDays < 1 ? 1 : m.everyDays;
  for (var i = 0; i < days; i++) {
    // UTC days, so a clock change never moves one.
    final at = DateTime.utc(now.year, now.month, now.day + i)
        .difference(
          DateTime.utc(m.startDate.year, m.startDate.month, m.startDate.day),
        )
        .inDays;
    if (at >= 0 && at < m.durationDays && at % every == 0) return true;
  }
  return false;
}

/// Archived, or past its last day.
bool hasEnded(Medicine m, DateTime now) =>
    !m.isActive ||
    (lastDay(m)?.isBefore(DateTime(now.year, now.month, now.day)) ?? false);
