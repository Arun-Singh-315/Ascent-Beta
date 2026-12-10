import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart' show DateFormat;

/// One to-do, reduced to what pattern-finding needs.
@immutable
class TaskSample {
  const TaskSample({required this.title, required this.day, this.at});

  final String title;

  /// The day it belonged to (done, else planned, else created).
  final DateTime day;

  /// Its time of day, when it had one.
  final DateTime? at;
}

/// A phrase the person types often, ready to drop into capture.
@immutable
class LearnedPhrase {
  const LearnedPhrase(this.text, this.count);

  /// "Gym at 7 am", or just "Gym" when its time varies.
  final String text;
  final int count;
}

/// A thing done on the same weekdays most weeks, worth making a routine.
@immutable
class RoutineSuggestion {
  const RoutineSuggestion({
    required this.title,
    required this.weekdays,
    required this.hour,
    required this.minute,
  });

  final String title;

  /// 1 = Monday … 7 = Sunday, ascending.
  final List<int> weekdays;
  final int hour, minute;

  /// The plan engine's rule: daily, weekdays or custom_days.
  String get rule => weekdays.length == 7
      ? 'daily'
      : listEquals(weekdays, const [1, 2, 3, 4, 5])
      ? 'weekdays'
      : 'custom_days';

  /// "every day", "on weekdays" or "on Mon and Wed".
  String get daysLabel {
    if (rule == 'daily') return 'every day';
    if (rule == 'weekdays') return 'on weekdays';
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final n = [for (final d in weekdays) names[d - 1]];
    return n.length == 1
        ? 'on ${n.single}'
        : 'on ${n.sublist(0, n.length - 1).join(', ')} and ${n.last}';
  }

  /// "7 am" or "7:30 pm".
  String get timeLabel => _clock(hour, minute);
}

String normalizeTitle(String t) =>
    t.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String _clock(int hour, int minute) => DateFormat(
  minute == 0 ? 'h a' : 'h:mm a',
).format(DateTime(2000, 1, 1, hour, minute)).toLowerCase();

/// The usual time of [times] when most of them (≥ 60%) share one, else null.
(int, int)? _usualTime(List<DateTime> times) {
  if (times.isEmpty) return null;
  final counts = <(int, int), int>{};
  for (final t in times) {
    final k = (t.hour, t.minute);
    counts[k] = (counts[k] ?? 0) + 1;
  }
  final best = counts.entries.reduce((a, b) => a.value >= b.value ? a : b);
  return best.value / times.length >= .6 ? best.key : null;
}

/// The person's most typed to-dos from the last 60 days: at least twice,
/// most frequent first (then most recent), at most [max]. The title keeps
/// its latest spelling, plus "at 7 am" when it is usually at one time.
List<LearnedPhrase> learnedPhrases(
  List<TaskSample> samples,
  DateTime now, {
  int max = 4,
}) {
  final since = now.subtract(const Duration(days: 60));
  final groups = <String, List<TaskSample>>{};
  for (final s in samples) {
    if (s.day.isBefore(since) || s.title.trim().isEmpty) continue;
    groups.putIfAbsent(normalizeTitle(s.title), () => []).add(s);
  }
  final ranked = groups.values.where((g) => g.length >= 2).toList()
    ..sort((a, b) {
      final byCount = b.length.compareTo(a.length);
      if (byCount != 0) return byCount;
      DateTime latest(List<TaskSample> g) =>
          g.map((s) => s.day).reduce((x, y) => x.isAfter(y) ? x : y);
      return latest(b).compareTo(latest(a));
    });
  return [
    for (final g in ranked.take(max))
      () {
        final latest = g.reduce((a, b) => a.day.isAfter(b.day) ? a : b);
        final time = _usualTime([
          for (final s in g)
            if (s.at != null) s.at!,
        ]);
        final title = latest.title.trim();
        return LearnedPhrase(
          time == null ? title : '$title at ${_clock(time.$1, time.$2)}',
          g.length,
        );
      }(),
  ];
}

/// The strongest weekly habit in the last four full weeks that isn't
/// already a routine: a title that landed on the same weekday in at least
/// three of those weeks. Null when there is none.
///
/// [exclude] holds normalized titles that are already routines or that
/// the person said "Not now" to.
RoutineSuggestion? suggestRoutine(
  List<TaskSample> samples,
  DateTime now, {
  Set<String> exclude = const {},
}) {
  final today = DateTime(now.year, now.month, now.day);
  final start = today.subtract(const Duration(days: 28));
  final byTitle = <String, List<TaskSample>>{};
  for (final s in samples) {
    final day = DateTime(s.day.year, s.day.month, s.day.day);
    if (day.isBefore(start) || !day.isBefore(today)) continue;
    final key = normalizeTitle(s.title);
    if (key.isEmpty || exclude.contains(key)) continue;
    byTitle.putIfAbsent(key, () => []).add(s);
  }
  RoutineSuggestion? best;
  var bestScore = 0;
  for (final group in byTitle.values) {
    // Which weeks (0–3) each weekday was seen in.
    final weeks = <int, Set<int>>{};
    for (final s in group) {
      final day = DateTime(s.day.year, s.day.month, s.day.day);
      final week = day.difference(start).inDays ~/ 7;
      weeks.putIfAbsent(day.weekday, () => {}).add(week);
    }
    final days = [
      for (final e in weeks.entries)
        if (e.value.length >= 3) e.key,
    ]..sort();
    if (days.isEmpty) continue;
    final score = days.fold<int>(0, (v, d) => v + weeks[d]!.length);
    if (score <= bestScore) continue;
    final time =
        _usualTime([
          for (final s in group)
            if (s.at != null) s.at!,
        ]) ??
        (9, 0);
    final latest = group.reduce((a, b) => a.day.isAfter(b.day) ? a : b);
    bestScore = score;
    best = RoutineSuggestion(
      title: latest.title.trim(),
      weekdays: days,
      hour: time.$1,
      minute: time.$2,
    );
  }
  return best;
}
