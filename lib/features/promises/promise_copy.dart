import '../../core/promises/promise_service.dart';

String _plural(int n, String one, String many) => n == 1 ? one : many;

/// "Day 8 of 21", or "Day 8" for an ongoing promise.
String promiseDayLabel(PromiseProgress p) => p.length == null
    ? 'Day ${p.dayNumber}'
    : 'Day ${p.dayNumber} of ${p.length}';

/// Short facts under the dots, most motivating first.
List<String> promiseFacts(PromiseProgress p) => [
  if (p.streak > 1) '${p.streak}-day streak',
  if (p.daysLeft != null && p.daysLeft! > 0)
    '${p.daysLeft} ${_plural(p.daysLeft!, 'day', 'days')} to go'
  else if (p.daysLeft == 0 && !p.finished)
    'Last day',
  if (p.graceLeft > 0)
    '${p.graceLeft} grace ${_plural(p.graceLeft, 'day', 'days')} left',
];

/// The line shown once today is answered.
String promiseAnsweredLine(PromiseProgress p) {
  if (p.keptToday) {
    if (p.daysLeft == 0) return 'Kept today. That was the last day!';
    return 'Kept today. See you tomorrow.';
  }
  final todayMark = p.days.length >= p.dayNumber
      ? p.days[p.dayNumber - 1]
      : DayMark.missed;
  return todayMark == DayMark.grace
      ? 'Not today. A grace day keeps your streak safe.'
      : 'Not today. Tomorrow is a fresh start.';
}

/// The finish line: "You kept 19 of 21 days."
String promiseFinishLine(PromiseProgress p) =>
    'You kept ${p.kept} of ${p.length ?? p.days.length} days.';

/// Streaks worth one small celebration.
const promiseMilestones = {7, 14, 21, 30, 50, 66, 100, 365};

/// Examples that create a real promise in one tap.
const promiseStarters = [
  'Walk 20 minutes',
  'No phone after 10 pm',
  'Read 10 pages',
];

/// The next streak milestone within the run and how many more kept days
/// it needs, or null when none is left.
(int target, int need)? nextMilestone(PromiseProgress p) {
  final sorted = promiseMilestones.toList()..sort();
  for (final m in sorted) {
    if (m <= p.streak) continue;
    if (p.length != null && m > p.length!) return null;
    return (m, m - p.streak);
  }
  return null;
}

/// "3 more kept days for a 7-day streak", or null.
String? promiseMilestoneLine(PromiseProgress p) {
  final n = nextMilestone(p);
  if (n == null) return null;
  final (target, need) = n;
  return '$need more kept ${_plural(need, 'day', 'days')} for a '
      '$target-day streak';
}

/// One square of the promise calendar.
class PromiseCell {
  const PromiseCell(this.day, this.mark, {this.isToday = false});
  final DateTime day;

  /// Null for days outside the run (before it began or after it ends).
  final DayMark? mark;
  final bool isToday;
}

/// The run laid out in Monday-first weeks. [recentDays] keeps only the
/// weeks that cover the last that many days up to today (Home and lists);
/// null shows the whole run (the detail).
List<List<PromiseCell>> promiseWeeks(
  DateTime startDay,
  PromiseProgress p,
  DateTime now, {
  int? recentDays,
}) {
  DateTime d0(DateTime d) => DateTime(d.year, d.month, d.day);
  final start = d0(startDay);
  final today = d0(now);
  final runEnd = start.add(Duration(days: p.days.length - 1));
  var from = start;
  var to = runEnd.isBefore(today) ? today : runEnd;
  if (recentDays != null) {
    final a = today.subtract(Duration(days: recentDays - 1));
    from = a.isAfter(start) ? a : start;
    to = today;
  }
  from = from.subtract(Duration(days: from.weekday - 1));
  to = to.add(Duration(days: 7 - to.weekday));
  final weeks = <List<PromiseCell>>[];
  for (var w = from; !w.isAfter(to); w = w.add(const Duration(days: 7))) {
    weeks.add([
      for (var i = 0; i < 7; i++)
        () {
          final day = DateTime(w.year, w.month, w.day + i);
          final idx = DateTime.utc(
            day.year,
            day.month,
            day.day,
          ).difference(DateTime.utc(start.year, start.month, start.day)).inDays;
          final mark = idx >= 0 && idx < p.days.length ? p.days[idx] : null;
          return PromiseCell(day, mark, isToday: day == today);
        }(),
    ]);
  }
  return weeks;
}
