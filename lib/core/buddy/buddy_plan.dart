import 'package:intl/intl.dart';

/// Pure helpers for plans Buddy builds while you chat. No Flutter, no
/// database, so they are easy to check.

/// Tap answers Buddy offers under a question: a last line like
/// `[[Before 9|After dinner|Not sure]]`. Returns the message without that
/// line, and the answers (at most 4, each trimmed, empty ones dropped).
(String, List<String>) splitQuickReplies(String text) {
  final m = RegExp(r'\[\[([^\[\]]*)\]\]\s*$').firstMatch(text);
  if (m == null) return (text.trim(), const []);
  final replies = [
    for (final r in m.group(1)!.split('|'))
      if (r.trim().isNotEmpty) r.trim(),
  ].take(4).toList();
  return (text.substring(0, m.start).trim(), replies);
}

/// The items of [plan] as maps, sorted by day then time (any-time last).
List<Map<String, dynamic>> planItems(Map<String, dynamic> plan) => [
  for (final i in (plan['items'] as List? ?? const []))
    if (i is Map) Map<String, dynamic>.from(i),
]..sort((a, b) => _sortKey(a).compareTo(_sortKey(b)));

String _sortKey(Map<String, dynamic> i) =>
    '${i['date'] ?? ''} ${(i['time'] as String?)?.padLeft(5, '0') ?? '99:99'}';

/// [plan] with [items] in place of its own.
Map<String, dynamic> withItems(
  Map<String, dynamic> plan,
  List<Map<String, dynamic>> items,
) => {...plan, 'items': items};

/// "9:30 am" from "09:30"; "Any time" when there is none.
String planTimeLabel(String? hm) {
  final p = parseHm(hm);
  if (p == null) return 'Any time';
  return DateFormat(
    'h:mm a',
  ).format(DateTime(2000, 1, 1, p.$1, p.$2)).toLowerCase();
}

/// (hour, minute) from "H:MM" / "HH:MM", or null.
(int, int)? parseHm(String? hm) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch((hm ?? '').trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!), min = int.parse(m.group(2)!);
  if (h > 23 || min > 59) return null;
  return (h, min);
}

/// "HH:MM" for [h]:[m].
String formatHm(int h, int m) =>
    '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';

/// One line about a plan: "4 things · ends 10:00 pm".
String planSummary(Map<String, dynamic> plan) {
  final items = planItems(plan);
  final n = items.length;
  final parts = ['$n ${n == 1 ? 'thing' : 'things'}'];
  final total = items.fold<int>(
    0,
    (sum, i) => sum + ((i['minutes'] as num?)?.toInt() ?? 0),
  );
  if (total > 0) parts.add(planLengthLabel(total));
  DateTime? end;
  for (final i in items) {
    final p = parseHm(i['time'] as String?);
    final day = DateTime.tryParse(i['date'] as String? ?? '');
    if (p == null || day == null) continue;
    final e = DateTime(
      day.year,
      day.month,
      day.day,
      p.$1,
      p.$2,
    ).add(Duration(minutes: (i['minutes'] as num?)?.toInt() ?? 0));
    if (end == null || e.isAfter(end)) end = e;
  }
  if (end != null) {
    parts.add('ends ${DateFormat('h:mm a').format(end).toLowerCase()}');
  }
  return parts.join(' · ');
}

/// "45 min", "1 h", "1 h 30 min".
String planLengthLabel(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return '$m min';
  return m == 0 ? '$h h' : '$h h $m min';
}

/// When [item] ends ("until 6:45 pm"), or null without a time and length.
String? planUntilLabel(Map<String, dynamic> item) {
  final p = parseHm(item['time'] as String?);
  final minutes = (item['minutes'] as num?)?.toInt();
  if (p == null || minutes == null || minutes <= 0) return null;
  final end = DateTime(2000, 1, 1, p.$1, p.$2).add(Duration(minutes: minutes));
  return 'until ${DateFormat('h:mm a').format(end).toLowerCase()}';
}

/// "every day", "on weekdays" or "on Mon and Wed" for weekdays 1–7.
String repeatLabel(List<int> days) {
  final d = days.toSet().toList()..sort();
  if (d.length == 7) return 'every day';
  if (d.length == 5 && d.first == 1 && d.last == 5) return 'on weekdays';
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  final n = [for (final x in d) names[x - 1]];
  return n.length == 1
      ? 'on ${n.single}'
      : 'on ${n.sublist(0, n.length - 1).join(', ')} and ${n.last}';
}

/// Weekdays (1–7) an item repeats on; empty for a one-off.
List<int> repeatDays(Map<String, dynamic> item) => [
  for (final v in (item['repeat'] as List? ?? const []))
    if (v is num && v >= 1 && v <= 7) v.toInt(),
]..sort();

// -- Quick tweaks -------------------------------------------------------------
//
// The tap answers under a plan ("Start 30 min later", "Add a break",
// "Lighter") change the times on the card right away, the same way on the
// phone and with the online model, so a tap is never just a message.

/// Tap answers that change the plan in place.
const planTweakLater = 'Start 30 min later';
const planTweakBreak = 'Add a break';
const planTweakLighter = 'Lighter';

/// [plan] after the tweak [label], with a note of what changed, or null
/// when [label] isn't a tweak or the plan has nothing to change.
Map<String, dynamic>? planTweaked(Map<String, dynamic> plan, String label) {
  final later = RegExp(
    r'^start (\d+) ?min(ute)?s? later$',
  ).firstMatch(label.trim().toLowerCase());
  final items = planItems(plan);
  if (items.isEmpty) return null;
  if (later != null) {
    final by = int.parse(later.group(1)!);
    if (!items.any((i) => _startOf(i) != null)) return null;
    return {
      ...withItems(plan, [for (final i in items) _shifted(i, by)]),
      'change': 'Starting $by min later',
    };
  }
  if (label == planTweakBreak) {
    return {...planWithBreak(plan), 'change': 'Added a 15 min break'};
  }
  if (label == planTweakLighter) {
    return {...planLighter(plan), 'change': 'Trimmed each block a little'};
  }
  return null;
}

DateTime? _startOf(Map<String, dynamic> i) {
  final hm = parseHm(i['time'] as String?);
  final d = DateTime.tryParse(i['date'] as String? ?? '');
  if (hm == null || d == null) return null;
  return DateTime(d.year, d.month, d.day, hm.$1, hm.$2);
}

int _minutesOf(Map<String, dynamic> i) => (i['minutes'] as num?)?.toInt() ?? 0;

Map<String, dynamic> _at(Map<String, dynamic> i, DateTime at) => {
  ...i,
  'date': DateFormat('yyyy-MM-dd').format(at),
  'time': formatHm(at.hour, at.minute),
};

Map<String, dynamic> _shifted(Map<String, dynamic> i, int by) {
  final s = _startOf(i);
  return s == null ? i : _at(i, s.add(Duration(minutes: by)));
}

/// Each block a quarter shorter (to the nearest 5 min, at least 15), and
/// rows that ran back to back pulled up, so the plan ends earlier.
Map<String, dynamic> planLighter(Map<String, dynamic> plan) {
  final out = <Map<String, dynamic>>[];
  DateTime? oldEnd, newEnd;
  for (final i in planItems(plan)) {
    final m = _minutesOf(i);
    var next = m <= 0
        ? i
        : {...i, 'minutes': ((m * .75) / 5).round().clamp(3, 999) * 5};
    final start = _startOf(i);
    if (start != null) {
      final moved = oldEnd != null && newEnd != null && !start.isAfter(oldEnd)
          ? newEnd
          : start;
      next = _at(next, moved);
      oldEnd = start.add(Duration(minutes: m));
      newEnd = moved.add(Duration(minutes: _minutesOf(next)));
    }
    out.add(next);
  }
  return withItems(plan, out);
}

/// A 15 min break after the row nearest the middle, with everything after it
/// pushed back 15 min. Without times, the break is simply added.
Map<String, dynamic> planWithBreak(Map<String, dynamic> plan) {
  final items = planItems(plan);
  final timed = [
    for (final i in items)
      if (_startOf(i) != null) i,
  ];
  if (timed.isEmpty) {
    return withItems(plan, [
      ...items,
      {
        'kind': 'todo',
        'title': 'Break',
        'minutes': 15,
        if (items.isNotEmpty) 'date': ?items.first['date'],
      },
    ]);
  }
  final after = timed[(timed.length - 1) ~/ 2];
  final at = _startOf(after)!.add(Duration(minutes: _minutesOf(after)));
  return withItems(plan, [
    for (final i in items)
      if (!identical(i, after) && !(_startOf(i)?.isBefore(at) ?? true))
        _shifted(i, 15)
      else
        i,
    _at({'kind': 'todo', 'title': 'Break', 'minutes': 15}, at),
  ]);
}
