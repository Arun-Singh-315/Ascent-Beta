import 'package:intl/intl.dart';

import 'buddy_plan.dart';

/// How a plan holds up, checked like a coach would before you commit:
/// overlaps, long stretches with no break, running into wind-down, rows
/// already in the past. Each problem comes with a one-tap fix.
///
/// Pure, so it works offline and is easy to check.
enum CheckLevel { good, warn }

/// What a fix does to the plan.
enum CheckFix { pack, addBreak, lighter, later }

class PlanCheck {
  const PlanCheck(this.level, this.text, {this.fix, this.fixLabel});
  final CheckLevel level;
  final String text;
  final CheckFix? fix;
  final String? fixLabel;
}

/// Planning stops here; later is wind-down.
const windDownHour = 22;

/// After this long without a pause, a break is suggested.
const _longStretch = 120;

/// A row's start and end, when it has a time.
(DateTime, DateTime)? rowSpan(Map<String, dynamic> i) {
  final hm = parseHm(i['time'] as String?);
  final d = DateTime.tryParse(i['date'] as String? ?? '');
  if (hm == null || d == null) return null;
  final s = DateTime(d.year, d.month, d.day, hm.$1, hm.$2);
  return (s, s.add(Duration(minutes: (i['minutes'] as num?)?.toInt() ?? 0)));
}

/// The timed rows of [plan] in order, with their spans.
List<(Map<String, dynamic>, DateTime, DateTime)> timedRows(
  Map<String, dynamic> plan,
) => [
  for (final i in planItems(plan))
    if (rowSpan(i) case (final s, final e)) (i, s, e),
];

/// The checks for [plan] at [now]: problems first, then what's good.
List<PlanCheck> planChecks(Map<String, dynamic> plan, DateTime now) {
  final rows = timedRows(plan);
  if (rows.isEmpty) return const [];
  final warn = <PlanCheck>[], good = <PlanCheck>[];

  // Overlaps.
  (String, String, int)? clash;
  for (var k = 1; k < rows.length; k++) {
    final (a, _, aEnd) = rows[k - 1];
    final (b, bStart, _) = rows[k];
    if (bStart.isBefore(aEnd)) {
      clash = (
        a['title'] as String,
        b['title'] as String,
        aEnd.difference(bStart).inMinutes,
      );
      break;
    }
  }
  if (clash != null) {
    warn.add(
      PlanCheck(
        CheckLevel.warn,
        '${clash.$1} and ${clash.$2} overlap by ${clash.$3} min',
        fix: CheckFix.pack,
        fixLabel: 'Line them up',
      ),
    );
  } else {
    good.add(const PlanCheck(CheckLevel.good, 'Nothing overlaps'));
  }

  // Long stretches without a pause.
  final hasBreak = rows.any(
    (r) => (r.$1['title'] as String).toLowerCase().contains('break'),
  );
  var stretch = 0, longest = 0;
  DateTime? prevEnd;
  for (final (i, s, e) in rows) {
    final isBreak = (i['title'] as String).toLowerCase().contains('break');
    final gap = prevEnd == null ? 999 : s.difference(prevEnd).inMinutes;
    stretch = isBreak || gap >= 10 ? 0 : stretch;
    if (!isBreak) stretch += e.difference(s).inMinutes;
    if (stretch > longest) longest = stretch;
    prevEnd = e;
  }
  if (longest > _longStretch) {
    warn.add(
      PlanCheck(
        CheckLevel.warn,
        '${planLengthLabel(longest)} with no pause',
        fix: CheckFix.addBreak,
        fixLabel: 'Add a break',
      ),
    );
  } else if (hasBreak) {
    good.add(const PlanCheck(CheckLevel.good, 'Has a break'));
  } else if (rows.length > 1) {
    good.add(const PlanCheck(CheckLevel.good, 'Short stretches, easy pace'));
  }

  // Wind-down.
  final end = rows.map((r) => r.$3).reduce((a, b) => a.isAfter(b) ? a : b);
  final windDown = DateTime(end.year, end.month, end.day, windDownHour);
  final endLabel = DateFormat('h:mm a').format(end).toLowerCase();
  if (end.isAfter(windDown)) {
    warn.add(
      PlanCheck(
        CheckLevel.warn,
        'Runs to $endLabel, into wind-down',
        fix: CheckFix.lighter,
        fixLabel: 'Make it lighter',
      ),
    );
  } else {
    good.add(PlanCheck(CheckLevel.good, 'Done by $endLabel'));
  }

  // Already in the past.
  final first = rows.first.$2;
  if (first.isBefore(now.subtract(const Duration(minutes: 5)))) {
    final late = now.difference(first).inMinutes;
    warn.add(
      PlanCheck(
        CheckLevel.warn,
        '${rows.first.$1['title']} was due ${planLengthLabel(late)} ago',
        fix: CheckFix.later,
        fixLabel: 'Start from now',
      ),
    );
  }
  return [...warn, ...good];
}

/// [plan] with overlaps lined up: each timed row starts no earlier than the
/// one before it ends.
Map<String, dynamic> planPacked(Map<String, dynamic> plan) {
  DateTime? prevEnd;
  final out = <Map<String, dynamic>>[];
  for (final i in planItems(plan)) {
    final span = rowSpan(i);
    if (span == null) {
      out.add(i);
      continue;
    }
    var (s, e) = span;
    if (prevEnd != null && s.isBefore(prevEnd)) {
      e = prevEnd.add(e.difference(s));
      s = prevEnd;
    }
    out.add({
      ...i,
      'date': DateFormat('yyyy-MM-dd').format(s),
      'time': formatHm(s.hour, s.minute),
    });
    prevEnd = e;
  }
  return withItems(plan, out);
}

/// [plan] with [fix] applied, and a note of what changed.
Map<String, dynamic>? planFixed(
  Map<String, dynamic> plan,
  CheckFix fix,
  DateTime now,
) => switch (fix) {
  CheckFix.pack => {...planPacked(plan), 'change': 'Lined them up'},
  CheckFix.addBreak => planTweaked(plan, planTweakBreak),
  CheckFix.lighter => planTweaked(plan, planTweakLighter),
  CheckFix.later => () {
    final rows = timedRows(plan);
    if (rows.isEmpty) return null;
    final from = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      (now.minute / 5).ceil() * 5,
    );
    final by = from.difference(rows.first.$2).inMinutes;
    return by <= 0 ? null : planTweaked(plan, 'Start $by min later');
  }(),
};

/// How full the plan's window is: busy minutes, the window's minutes.
(int, int) planLoad(Map<String, dynamic> plan) {
  final rows = timedRows(plan);
  if (rows.isEmpty) return (0, 0);
  final start = rows.first.$2;
  final end = rows.map((r) => r.$3).reduce((a, b) => a.isAfter(b) ? a : b);
  final busy = rows.fold<int>(
    0,
    (sum, r) => sum + r.$3.difference(r.$2).inMinutes,
  );
  return (busy, end.difference(start).inMinutes);
}
