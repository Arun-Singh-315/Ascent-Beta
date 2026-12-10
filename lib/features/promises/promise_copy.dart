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

/// How a promise of [kind] is asked about and answered.
({String question, String kept, String missed, String title, String hint})
promiseKindCopy(PromiseKind kind) => switch (kind) {
  PromiseKind.daily => (
    title: 'Do it daily',
    hint: 'e.g. Walk 20 minutes',
    question: 'Did you keep it today?',
    kept: 'Kept it',
    missed: 'Not today',
  ),
  PromiseKind.avoid => (
    title: 'Avoid something',
    hint: 'e.g. No sugar after 8 pm',
    question: 'Did you stay clean today?',
    kept: 'Stayed clean',
    missed: 'Slipped',
  ),
  PromiseKind.weekly => (
    title: 'A few times a week',
    hint: 'e.g. Gym',
    question: 'Fit one in today?',
    kept: 'Done today',
    missed: '',
  ),
  PromiseKind.byTime => (
    title: 'By a time each day',
    hint: 'e.g. Sleep by 11 pm',
    question: 'On time today?',
    kept: 'On time',
    missed: 'Late',
  ),
};

/// Why a day was missed, as one-tap chips.
const missReasons = ['Tired', 'Busy', 'Forgot', 'Social', 'Other'];

const _weekdays = [
  'Mondays',
  'Tuesdays',
  'Wednesdays',
  'Thursdays',
  'Fridays',
  'Saturdays',
  'Sundays',
];

/// A pattern in the misses, once there are a few: "You miss most on
/// Saturdays · mostly Busy". Null until there is something to say.
String? promiseInsight(PromiseView v) {
  final misses = v.checkIns.where((c) => c.result == 'missed').toList();
  if (misses.length < 3) return null;
  final byDay = <int, int>{};
  final byReason = <String, int>{};
  for (final m in misses) {
    byDay[m.day.weekday] = (byDay[m.day.weekday] ?? 0) + 1;
    if (m.reason != null) byReason[m.reason!] = (byReason[m.reason!] ?? 0) + 1;
  }
  final day =
      (byDay.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .first;
  final reason =
      (byReason.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
          .firstOrNull;
  final parts = [
    if (day.value >= 2) 'You miss most on ${_weekdays[day.key - 1]}',
    if (reason != null && reason.value >= 2) 'mostly ${reason.key}',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// A starter promise in a pack.
class PromiseTemplate {
  const PromiseTemplate(
    this.title, {
    this.kind = PromiseKind.daily,
    this.target,
  });
  final String title;
  final PromiseKind kind;
  final int? target;
}

/// Ready-made packs: tick a few and add them together.
const promisePacks = <String, List<PromiseTemplate>>{
  'Health': [
    PromiseTemplate('Drink 8 glasses of water'),
    PromiseTemplate('Walk 20 minutes'),
    PromiseTemplate('Sleep by 11 pm', kind: PromiseKind.byTime),
    PromiseTemplate('Gym', kind: PromiseKind.weekly, target: 3),
  ],
  'Mind': [
    PromiseTemplate('Write 3 lines in a journal'),
    PromiseTemplate('No phone after 10 pm', kind: PromiseKind.avoid),
    PromiseTemplate('10 minutes of quiet'),
  ],
  'Money': [
    PromiseTemplate('No impulse buys', kind: PromiseKind.avoid),
    PromiseTemplate('Log every spend'),
    PromiseTemplate('Cook at home', kind: PromiseKind.weekly, target: 4),
  ],
  'Study': [
    PromiseTemplate('Study 1 hour'),
    PromiseTemplate('Read 10 pages'),
    PromiseTemplate('Practise a skill', kind: PromiseKind.weekly, target: 3),
  ],
};
