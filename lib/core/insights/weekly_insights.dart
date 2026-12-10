import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../database/app_database.dart';
import '../finance/fin_engine.dart';
import '../finance/fin_summary.dart';
import '../finance/fin_types.dart';
import '../health/health_connect.dart';
import '../occurrences/occurrence.dart' as occ;

/// One week, Monday 00:00 to the next Monday. The current week is cut at
/// the end of today, and the week before it at the same weekday, so five
/// days are never compared with seven.
@immutable
class WeekWindow {
  const WeekWindow(this.from, this.to, this.prevFrom, this.prevTo);
  final DateTime from, to, prevFrom, prevTo;

  /// [offset] 0 = this week so far, 1 = last week, and so on.
  static WeekWindow of(DateTime now, {int offset = 0}) {
    final monday = DateTime(
      now.year,
      now.month,
      now.day - (now.weekday - 1) - 7 * offset,
    );
    final fullEnd = DateTime(monday.year, monday.month, monday.day + 7);
    final prevFrom = DateTime(monday.year, monday.month, monday.day - 7);
    if (offset > 0) return WeekWindow(monday, fullEnd, prevFrom, monday);
    final days = now.weekday; // Mon = 1 … Sun = 7
    return WeekWindow(
      monday,
      DateTime(monday.year, monday.month, monday.day + days),
      prevFrom,
      DateTime(prevFrom.year, prevFrom.month, prevFrom.day + days),
    );
  }
}

/// What happened in one stretch of days. Null means "no data at all", so
/// the line is left out rather than showing a zero.
@immutable
class WeekNumbers {
  const WeekNumbers({
    this.done = 0,
    this.dosesTaken = 0,
    this.dosesDue = 0,
    this.waterByDay = const [],
    this.focusSeconds = 0,
    this.spentMinor = 0,
    this.spendCount = 0,
    this.promisesKept = 0,
    this.promisesAnswered = 0,
    this.stepsByDay = const [],
    this.sleepByNight = const [],
  });

  final int done;
  final int dosesTaken, dosesDue;

  /// Millilitres per day, Monday first, one entry per day in the window.
  final List<int> waterByDay;
  final int focusSeconds;
  final int spentMinor, spendCount;
  final int promisesKept, promisesAnswered;

  /// From Health Connect when it's on; empty otherwise.
  final List<int> stepsByDay, sleepByNight;

  int get waterTotal => waterByDay.fold(0, (a, b) => a + b);
}

enum WeekArea { things, medicine, water, steps, sleep, focus, money, promises }

/// The average of the days that have a value (a day the phone recorded
/// nothing doesn't pull the average down), or 0.
int _avgOfSome(List<int> xs) {
  final some = xs.where((x) => x > 0).toList();
  return some.isEmpty ? 0 : some.reduce((a, b) => a + b) ~/ some.length;
}

String _count(int n) => NumberFormat.decimalPattern('en_IN').format(n);

/// One line on "Your week": what it was, and last week for comparison.
@immutable
class WeekLine {
  const WeekLine(this.area, this.value, {this.detail, this.before});
  final WeekArea area;

  /// "12 done", "92% taken".
  final String value;

  /// Extra context ("Best day: Tue, 2.4 L").
  final String? detail;

  /// "Last week: 9". Null when last week had nothing.
  final String? before;
}

String _plural(int n, String one, [String? many]) =>
    '$n ${n == 1 ? one : (many ?? '${one}s')}';

/// "3 h 20 min", "45 min".
String focusText(int seconds) {
  final m = (seconds / 60).round();
  if (m < 60) return '$m min';
  final h = m ~/ 60, r = m % 60;
  return r == 0 ? '$h h' : '$h h $r min';
}

/// "1.8 L", "750 ml".
String waterText(int ml) {
  if (ml < 1000) return '$ml ml';
  final l = (ml / 100).round() / 10;
  return '${l == l.roundToDouble() ? l.toInt() : l} L';
}

int? percent(int part, int whole) =>
    whole <= 0 ? null : (part * 100 / whole).round();

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// The lines for a week, in pillar order. An area shows only when this
/// week or the week before has something in it.
List<WeekLine> weekLines(
  WeekNumbers now,
  WeekNumbers before, {
  required String Function(int minor) money,
}) {
  final out = <WeekLine>[];
  if (now.done > 0 || before.done > 0) {
    out.add(
      WeekLine(
        WeekArea.things,
        '${now.done} done',
        before: before.done > 0 ? 'Last week: ${before.done}' : null,
      ),
    );
  }
  final pNow = percent(now.dosesTaken, now.dosesDue);
  final pBefore = percent(before.dosesTaken, before.dosesDue);
  if (pNow != null || pBefore != null) {
    out.add(
      WeekLine(
        WeekArea.medicine,
        pNow == null ? '–' : '$pNow% taken',
        detail: pNow == null
            ? null
            : '${now.dosesTaken} of ${_plural(now.dosesDue, 'dose')}',
        before: pBefore == null ? null : 'Last week: $pBefore%',
      ),
    );
  }
  if (now.waterTotal > 0 || before.waterTotal > 0) {
    final days = now.waterByDay.length;
    final avg = days == 0 ? 0 : now.waterTotal ~/ days;
    var best = -1;
    for (var i = 0; i < days; i++) {
      if (now.waterByDay[i] > 0 &&
          (best < 0 || now.waterByDay[i] > now.waterByDay[best])) {
        best = i;
      }
    }
    final bDays = before.waterByDay.length;
    out.add(
      WeekLine(
        WeekArea.water,
        avg == 0 ? '–' : '${waterText(avg)} a day',
        detail: best < 0
            ? null
            : 'Best day: ${_weekdays[best]}, '
                  '${waterText(now.waterByDay[best])}',
        before: before.waterTotal == 0 || bDays == 0
            ? null
            : 'Last week: ${waterText(before.waterTotal ~/ bDays)} a day',
      ),
    );
  }
  final steps = _avgOfSome(now.stepsByDay);
  final stepsBefore = _avgOfSome(before.stepsByDay);
  if (steps > 0 || stepsBefore > 0) {
    var best = -1;
    for (var i = 0; i < now.stepsByDay.length; i++) {
      if (now.stepsByDay[i] > 0 &&
          (best < 0 || now.stepsByDay[i] > now.stepsByDay[best])) {
        best = i;
      }
    }
    out.add(
      WeekLine(
        WeekArea.steps,
        steps > 0 ? '${_count(steps)} steps a day' : '–',
        detail: best < 0
            ? null
            : 'Best day: ${_weekdays[best]}, ${_count(now.stepsByDay[best])}',
        before: stepsBefore > 0 ? 'Last week: ${_count(stepsBefore)}' : null,
      ),
    );
  }
  final sleep = _avgOfSome(now.sleepByNight);
  final sleepBefore = _avgOfSome(before.sleepByNight);
  if (sleep > 0 || sleepBefore > 0) {
    out.add(
      WeekLine(
        WeekArea.sleep,
        sleep > 0 ? '${sleepText(sleep)} a night' : '–',
        before: sleepBefore > 0 ? 'Last week: ${sleepText(sleepBefore)}' : null,
      ),
    );
  }
  if (now.focusSeconds >= 60 || before.focusSeconds >= 60) {
    out.add(
      WeekLine(
        WeekArea.focus,
        now.focusSeconds >= 60 ? '${focusText(now.focusSeconds)} focused' : '–',
        before: before.focusSeconds >= 60
            ? 'Last week: ${focusText(before.focusSeconds)}'
            : null,
      ),
    );
  }
  if (now.spendCount > 0 || before.spendCount > 0) {
    out.add(
      WeekLine(
        WeekArea.money,
        now.spendCount > 0 ? '${money(now.spentMinor)} spent' : '–',
        detail: now.spendCount > 0 ? _plural(now.spendCount, 'payment') : null,
        before: before.spendCount > 0
            ? 'Last week: ${money(before.spentMinor)}'
            : null,
      ),
    );
  }
  if (now.promisesAnswered > 0 || before.promisesAnswered > 0) {
    out.add(
      WeekLine(
        WeekArea.promises,
        now.promisesAnswered > 0
            ? '${now.promisesKept} of ${_plural(now.promisesAnswered, 'day')} kept'
            : '–',
        before: before.promisesAnswered > 0
            ? 'Last week: ${before.promisesKept} of ${before.promisesAnswered}'
            : null,
      ),
    );
  }
  return out;
}

/// Reads one window's numbers from the local database.
class WeekService {
  WeekService(this.db, {DateTime Function()? clock, this.health})
    : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() clock;

  /// Health Connect, when it's turned on; steps and sleep come from it.
  final HealthConnect? health;

  Future<(WeekNumbers, WeekNumbers)> load(WeekWindow w) async =>
      (await numbers(w.from, w.to), await numbers(w.prevFrom, w.prevTo));

  Future<WeekNumbers> numbers(DateTime from, DateTime to) async {
    final now = clock();

    final tasks = db.taskTable;
    final done =
        await (db.selectOnly(tasks)
              ..addColumns([tasks.id.count()])
              ..where(
                tasks.actualCompletedDate.isBiggerOrEqualValue(from) &
                    tasks.actualCompletedDate.isSmallerThanValue(to) &
                    // Older doses kept a hidden to-do; they count under
                    // Medicine, not here.
                    tasks.id.isNotInQuery(
                      db.selectOnly(db.medicineLogTable)
                        ..addColumns([db.medicineLogTable.linkedTaskId])
                        ..where(db.medicineLogTable.linkedTaskId.isNotNull()),
                    ),
              ))
            .map((r) => r.read(tasks.id.count()) ?? 0)
            .getSingle();

    // Doses that were due by now; skipped ones aren't counted against you.
    String day(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    final last = to.subtract(const Duration(days: 1));
    final logs =
        await (db.select(db.medicineLogTable)..where(
              (l) =>
                  l.dateStr.isBiggerOrEqualValue(day(from)) &
                  l.dateStr.isSmallerOrEqualValue(day(last)),
            ))
            .get();
    var taken = 0, due = 0;
    for (final l in logs) {
      final at = occ.doseTime(l.dateStr, l.timeSlot);
      if (at == null || at.isAfter(now)) continue;
      if (l.isTaken) {
        taken++;
        due++;
      } else if (l.skipReason == null) {
        due++;
      }
    }

    final days = (to.difference(from).inHours / 24).round().clamp(1, 7);
    final water = List.filled(days, 0);
    final wl =
        await (db.select(db.waterLogTable)..where(
              (r) =>
                  r.date.isBiggerOrEqualValue(from) &
                  r.date.isSmallerThanValue(to),
            ))
            .get();
    for (final r in wl) {
      final i =
          DateTime(
            r.date.year,
            r.date.month,
            r.date.day,
          ).difference(from).inHours ~/
          24;
      if (i >= 0 && i < days) water[i] += r.amountMl;
    }

    final sessions = await db.timeSessionDao.getSessionsBetween(from, to);
    final focus = sessions
        .where((s) => s.endedAt != null)
        .fold<int>(0, (a, s) => a + s.durationSeconds);

    final t = db.financeTransactionTable;
    final txns =
        await (db.select(t)..where(
              (r) =>
                  r.date.isBiggerOrEqualValue(from) &
                  r.date.isSmallerThanValue(to) &
                  r.deletedAt.isNull(),
            ))
            .get();
    final lines = [for (final r in txns) FinEngine.lineOf(r)];
    final summary = FinSummary.of(lines, from: from, to: to);
    final spends = lines
        .where((l) => l.currency == 'INR' && l.kind.isSpending)
        .length;

    final checks =
        await (db.select(db.promiseCheckInTable)..where(
              (c) =>
                  c.day.isBiggerOrEqualValue(from) &
                  c.day.isSmallerThanValue(to) &
                  c.deletedAt.isNull(),
            ))
            .get();
    final kept = checks.where((c) => c.result == 'kept').length;

    var steps = const <int>[], sleep = const <int>[];
    final h = health;
    if (h != null) {
      try {
        final access = await h.granted();
        if (access.contains(HealthAccess.steps)) {
          final byDay = await h.stepsByDay(from, to);
          steps = [
            for (var i = 0; i < days; i++)
              byDay[day(DateTime(from.year, from.month, from.day + i))] ?? 0,
          ];
        }
        if (access.contains(HealthAccess.sleep)) {
          final (a, _) = lastNight(from);
          final (_, b) = lastNight(DateTime(to.year, to.month, to.day - 1));
          sleep = sleepByNight(await h.sleep(a, b), from, days);
        }
      } catch (_) {
        /* Health Connect busy or gone: show the rest. */
      }
    }

    return WeekNumbers(
      done: done,
      dosesTaken: taken,
      dosesDue: due,
      waterByDay: water,
      focusSeconds: focus,
      spentMinor: summary.spentMinor,
      spendCount: spends,
      promisesKept: kept,
      promisesAnswered: checks.length,
      stepsByDay: steps,
      sleepByNight: sleep,
    );
  }
}
