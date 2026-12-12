/// The plan pad: a plan written like a list on paper. Each line is one
/// thing; a line with a time keeps it, a line without one follows the line
/// before. Pure, so the screen stays thin and it is easy to check.
library;

import 'package:flutter/foundation.dart';

import '../services/quick_add_parser.dart';
import 'plan_recipe.dart';

String _hm(int h, int m) =>
    '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

(int, int)? _parseHm(String? s) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch((s ?? '').trim());
  if (m == null) return null;
  return (int.parse(m.group(1)!), int.parse(m.group(2)!));
}

/// One line of the pad.
@immutable
class PadLine {
  const PadLine(this.title, {this.time, this.minutes, this.taskId});

  final String title;

  /// "HH:MM" when this line has its own time; null to follow the one
  /// before.
  final String? time;
  final int? minutes;

  /// The to-do it already is (when editing a plan).
  final int? taskId;

  PadLine copyWith({
    String? title,
    String? time,
    int? minutes,
    bool clearTime = false,
    bool clearMinutes = false,
  }) => PadLine(
    title ?? this.title,
    time: clearTime ? null : (time ?? this.time),
    minutes: clearMinutes ? null : (minutes ?? this.minutes),
    taskId: taskId,
  );

  Map<String, dynamic> toJson() => {
    'title': title,
    'time': ?time,
    'minutes': ?minutes,
    'taskId': ?taskId,
  };

  static PadLine fromJson(Map m) => PadLine(
    '${m['title'] ?? ''}',
    time: m['time'] as String?,
    minutes: (m['minutes'] as num?)?.toInt(),
    taskId: (m['taskId'] as num?)?.toInt(),
  );

  @override
  bool operator ==(Object other) =>
      other is PadLine &&
      other.title == title &&
      other.time == time &&
      other.minutes == minutes &&
      other.taskId == taskId;

  @override
  int get hashCode => Object.hash(title, time, minutes, taskId);

  @override
  String toString() => 'PadLine($title, $time, $minutes, $taskId)';
}

/// What someone typed as one line ("gym 45m", "call mom at 7"), or null
/// for an empty line. A day in the text is ignored: the pad has one day.
PadLine? padLineFrom(String text, DateTime now) {
  final raw = text.trim();
  if (raw.isEmpty) return null;
  final r = parseQuickAdd(raw, now, ignore: const {QuickAddField.day});
  final title = r.title.trim().isEmpty ? raw : r.title.trim();
  return PadLine(
    title[0].toUpperCase() + title.substring(1),
    time: r.hour == null ? null : _hm(r.hour!, r.minute ?? 0),
    minutes: r.durationMinutes,
  );
}

/// When each line starts on [day]: a line's own time, else right after the
/// line before (its length, 30 min when none), the first starting at
/// [start] ("HH:MM"). Lines keep the order they were written in.
List<DateTime> padTimes(List<PadLine> lines, DateTime day, {String? start}) {
  final d = DateTime(day.year, day.month, day.day);
  final (sh, sm) = _parseHm(start) ?? (9, 0);
  var cursor = DateTime(d.year, d.month, d.day, sh, sm);
  final out = <DateTime>[];
  for (final l in lines) {
    final own = _parseHm(l.time);
    final at = own == null
        ? cursor
        : DateTime(d.year, d.month, d.day, own.$1, own.$2);
    out.add(at);
    cursor = at.add(Duration(minutes: (l.minutes ?? 0) > 0 ? l.minutes! : 30));
  }
  return out;
}

/// The next half hour from [now] ("HH:MM"), where a fresh plan for today
/// starts; 9:00 for another day.
String padStart(DateTime day, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  if (DateTime(day.year, day.month, day.day) != today) return '09:00';
  final next = now.minute < 30
      ? DateTime(now.year, now.month, now.day, now.hour, 30)
      : DateTime(now.year, now.month, now.day, now.hour + 1);
  return _hm(next.hour, next.minute);
}

/// The pad as a plan to add: one to-do per line at its time.
Map<String, dynamic> padToPlan(
  String title,
  DateTime day,
  List<PadLine> lines, {
  String? start,
}) {
  final times = padTimes(lines, day, start: start);
  return {
    'title': title.trim().isEmpty ? 'Your plan' : title.trim(),
    'items': [
      for (final (i, l) in lines.indexed)
        {
          'kind': 'todo',
          'title': l.title,
          'date': ymdOf(times[i]),
          'time': _hm(times[i].hour, times[i].minute),
          'minutes': ?l.minutes,
        },
    ],
  };
}

/// Moves line [from] so it ends up at [to]. A dragged line follows the
/// line above: it loses its own time, so it never jumps back.
List<PadLine> padMove(List<PadLine> lines, int from, int to) {
  final out = [...lines];
  final l = out.removeAt(from);
  out.insert(to.clamp(0, out.length), l.copyWith(clearTime: true));
  return out;
}
