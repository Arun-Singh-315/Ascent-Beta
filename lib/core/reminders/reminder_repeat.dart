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
