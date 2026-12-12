/// How a reminder repeats, stored as a short rule on the reminder:
/// `daily`, `weekdays`, `weekly:<1-7>`, `monthly:<1-31>`, `every:<n>`
/// (days). Pure, so it is easy to check.
library;

import 'package:intl/intl.dart';

/// The kinds of repeat, in the order the editor offers them.
enum RepeatKind { daily, weekdays, weekly, monthly, everyDays }

/// A parsed rule.
typedef Repeat = ({RepeatKind kind, int n});

Repeat? parseRepeat(String? rule) {
  final r = (rule ?? '').trim().toLowerCase();
  if (r.isEmpty) return null;
  if (r == 'daily') return (kind: RepeatKind.daily, n: 1);
  if (r == 'weekdays') return (kind: RepeatKind.weekdays, n: 0);
  final m = RegExp(r'^(weekly|monthly|every):(\d{1,3})$').firstMatch(r);
  if (m == null) return null;
  final n = int.parse(m.group(2)!);
  return switch (m.group(1)) {
    'weekly' when n >= 1 && n <= 7 => (kind: RepeatKind.weekly, n: n),
    'monthly' when n >= 1 && n <= 31 => (kind: RepeatKind.monthly, n: n),
    'every' when n >= 1 && n <= 365 => (kind: RepeatKind.everyDays, n: n),
    _ => null,
  };
}

String repeatRule(Repeat r) => switch (r.kind) {
  RepeatKind.daily => 'daily',
  RepeatKind.weekdays => 'weekdays',
  RepeatKind.weekly => 'weekly:${r.n}',
  RepeatKind.monthly => 'monthly:${r.n}',
  RepeatKind.everyDays => 'every:${r.n}',
};

String _ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

/// "Every day", "Weekdays", "Every Wednesday", "Monthly on the 10th",
/// "Every 3 days"; null for a reminder that happens once.
String? repeatName(String? rule) {
  final r = parseRepeat(rule);
  if (r == null) return null;
  return switch (r.kind) {
    RepeatKind.daily => 'Every day',
    RepeatKind.weekdays => 'Weekdays',
    RepeatKind.weekly =>
      'Every ${DateFormat('EEEE').format(DateTime(2024, 1, r.n))}',
    RepeatKind.monthly => 'Monthly on the ${_ordinal(r.n)}',
    RepeatKind.everyDays => r.n == 1 ? 'Every day' : 'Every ${r.n} days',
  };
}

/// The rule a kind gets for a reminder at [at] (weekly on its weekday,
/// monthly on its date).
String ruleFor(RepeatKind kind, DateTime at, {int everyDays = 2}) =>
    repeatRule((
      kind: kind,
      n: switch (kind) {
        RepeatKind.daily => 1,
        RepeatKind.weekdays => 0,
        RepeatKind.weekly => at.weekday,
        RepeatKind.monthly => at.day,
        RepeatKind.everyDays => everyDays,
      },
    ));

/// The next time a reminder repeating by [rule] is due after [after],
/// keeping [at]'s time of day. A monthly date past a short month's end
/// falls on its last day. Null when [rule] isn't a repeat.
DateTime? nextRepeat(String? rule, DateTime at, DateTime after) {
  final r = parseRepeat(rule);
  if (r == null) return null;
  DateTime on(DateTime d) =>
      DateTime(d.year, d.month, d.day, at.hour, at.minute);
  bool fits(DateTime d) => switch (r.kind) {
    RepeatKind.daily => true,
    RepeatKind.weekdays => d.weekday <= 5,
    RepeatKind.weekly => d.weekday == r.n,
    RepeatKind.monthly => false,
    RepeatKind.everyDays => false,
  };
  if (r.kind == RepeatKind.monthly) {
    for (var k = 0; k < 24; k++) {
      final month = DateTime(at.year, at.month + k);
      final last = DateTime(month.year, month.month + 1, 0).day;
      final c = on(DateTime(month.year, month.month, r.n > last ? last : r.n));
      if (c.isAfter(after)) return c;
    }
    return null;
  }
  if (r.kind == RepeatKind.everyDays) {
    var c = on(at);
    while (!c.isAfter(after)) {
      c = on(DateTime(c.year, c.month, c.day + r.n));
    }
    return c;
  }
  var d = DateTime(at.year, at.month, at.day);
  for (var k = 0; k < 400; k++) {
    final c = on(d);
    if (c.isAfter(after) && fits(d)) return c;
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return null;
}

const _weekdayWords = {
  'monday': 1,
  'mon': 1,
  'tuesday': 2,
  'tue': 2,
  'tues': 2,
  'wednesday': 3,
  'wed': 3,
  'thursday': 4,
  'thu': 4,
  'thurs': 4,
  'friday': 5,
  'fri': 5,
  'saturday': 6,
  'sat': 6,
  'sunday': 7,
  'sun': 7,
};

/// A repeat said in words ("every 10th", "on the 10th of every month",
/// "monthly", "every Monday", "weekly", "every 3 days", "daily",
/// "weekdays"), and the text without it. Null when there is none.
({String rule, String text})? repeatFromText(String text, DateTime now) {
  const ord = r'(\d{1,2})(?:st|nd|rd|th)?';
  final days = _weekdayWords.keys.join('|');
  final patterns = <(RegExp, String? Function(RegExpMatch))>[
    (
      RegExp(
        '\\b(?:on\\s+)?(?:the\\s+)?$ord\\s+of\\s+every\\s+month\\b',
        caseSensitive: false,
      ),
      (m) => 'monthly:${m[1]}',
    ),
    (
      RegExp(
        '\\bevery\\s+month\\s+on\\s+(?:the\\s+)?$ord\\b',
        caseSensitive: false,
      ),
      (m) => 'monthly:${m[1]}',
    ),
    (
      RegExp('\\bmonthly\\s+on\\s+(?:the\\s+)?$ord\\b', caseSensitive: false),
      (m) => 'monthly:${m[1]}',
    ),
    (
      RegExp(
        '\\bevery\\s+(\\d{1,2})(?:st|nd|rd|th)\\b(?:\\s+of\\s+(?:the\\s+)?month)?',
        caseSensitive: false,
      ),
      (m) => 'monthly:${m[1]}',
    ),
    (
      RegExp(r'\b(?:every\s+month|monthly)\b', caseSensitive: false),
      (_) => 'monthly:${now.day}',
    ),
    (
      RegExp('\\b(?:every|each)\\s+($days)\\b', caseSensitive: false),
      (m) => 'weekly:${_weekdayWords[m[1]!.toLowerCase()]}',
    ),
    (
      RegExp(r'\b(?:every\s+week|weekly)\b', caseSensitive: false),
      (_) => 'weekly:${now.weekday}',
    ),
    (
      RegExp(r'\bevery\s+(\d{1,3})\s+days\b', caseSensitive: false),
      (m) => 'every:${m[1]}',
    ),
    (
      RegExp(r'\b(?:on\s+)?(?:every\s+)?weekdays?\b', caseSensitive: false),
      (_) => 'weekdays',
    ),
    (
      RegExp(r'\b(?:every\s*day|daily)\b', caseSensitive: false),
      (_) => 'daily',
    ),
  ];
  for (final (re, rule) in patterns) {
    final m = re.firstMatch(text);
    if (m == null) continue;
    final r = rule(m);
    if (r == null || parseRepeat(r) == null) continue;
    final rest = (text.substring(0, m.start) + text.substring(m.end))
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    return (rule: r, text: rest);
  }
  return null;
}

/// The first time a reminder repeating by [rule] is due, at [hour]:[minute]
/// (10:00 when the text gave no time), from [now] on.
DateTime? firstRepeat(
  String rule,
  DateTime now, {
  int hour = 10,
  int minute = 0,
}) {
  final today = DateTime(now.year, now.month, now.day, hour, minute);
  final r = parseRepeat(rule);
  if (r == null) return null;
  if (r.kind == RepeatKind.monthly || r.kind == RepeatKind.weekly) {
    return nextRepeat(rule, today.subtract(const Duration(days: 1)), now);
  }
  return today.isAfter(now) &&
          (r.kind != RepeatKind.weekdays || today.weekday <= 5)
      ? today
      : nextRepeat(rule, today, now);
}
