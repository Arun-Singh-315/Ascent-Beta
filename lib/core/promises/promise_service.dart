import 'dart:math';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../utils/uuid.dart';

/// How one day of a promise looks on the dot row.
enum DayMark {
  /// Kept that day.
  kept,

  /// Missed, and no grace was left: the streak restarted.
  missed,

  /// Missed (or never answered) but forgiven by a grace day.
  grace,

  /// Today or yesterday, not answered yet. It can still be answered.
  open,

  /// Still ahead.
  future,

  /// A weekly promise's day off: not done, and that's fine.
  rest,
}

/// What kind of promise it is.
enum PromiseKind {
  /// Do something every day.
  daily,

  /// Stay away from something ("No sugar after 8 pm").
  avoid,

  /// A number of times a week ("Gym 3× a week").
  weekly,

  /// By a time each day ("Sleep by 11 pm").
  byTime;

  static PromiseKind from(String? v) =>
      PromiseKind.values.where((k) => k.name == v).firstOrNull ??
      PromiseKind.daily;
}

/// Everything the UI needs about one promise, computed on the device.
class PromiseProgress {
  const PromiseProgress({
    required this.dayNumber,
    required this.length,
    required this.kept,
    required this.missed,
    required this.graceAllowance,
    required this.graceUsed,
    required this.streak,
    required this.best,
    required this.today,
    required this.yesterdayOpen,
    required this.finished,
    required this.days,
    this.weekDone = 0,
    this.weekTarget,
  });

  /// Today's day number, 1-based, never past [length].
  final int dayNumber;

  /// Run length in days, or null for an ongoing promise.
  final int? length;
  final int kept, missed, graceAllowance, graceUsed, streak, best;

  /// Today's answer: 'kept', 'missed' or null.
  final String? today;

  /// Yesterday is in the run and still unanswered.
  final bool yesterdayOpen;

  /// Every day of the run has passed or been answered.
  final bool finished;

  /// One mark per day from day 1 to the end (or to today when ongoing).
  final List<DayMark> days;

  /// Weekly promises: days done this week and the week's target. For these
  /// [streak] and [best] count weeks that met the target.
  final int weekDone;
  final int? weekTarget;
  bool get weekly => weekTarget != null;

  int get graceLeft => max(0, graceAllowance - graceUsed);
  int? get daysLeft => length == null ? null : max(0, length! - dayNumber);
  bool get keptToday => today == 'kept';
  bool get answeredToday => today != null;
}

DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// Whole calendar days from [a] to [b] (daylight-saving safe).
int _daysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Works out streaks, grace and the dot row. Pure: same input, same output.
///
/// Grace (docs/PRODUCT.md §1.8, never shame): one forgiven day per 7 days of the
/// run (at least one). A missed day uses a grace if one is left, so the
/// streak carries on. Days older than yesterday that were never answered
/// count as missed; yesterday can still be answered.
PromiseProgress promiseProgress(
  PromiseRow promise,
  List<PromiseCheckInRow> checkIns,
  DateTime now,
) {
  final start = dayOf(promise.startDay);
  final today = dayOf(now);
  final length = promise.lengthDays;
  final answers = <int, String>{
    for (final c in checkIns)
      if (c.deletedAt == null) _daysBetween(start, c.day): c.result,
  };
  final todayIndex = max(0, _daysBetween(start, today));
  final lastIndex = length == null ? todayIndex : length - 1;
  final perWeek = promise.gracePerWeek;
  final span = length ?? (todayIndex + 1);
  final graceAllowance = perWeek == null
      ? max(1, span ~/ 7)
      : perWeek <= 0
      ? 0
      : max(perWeek, span ~/ 7 * perWeek);
  if (PromiseKind.from(promise.kind) == PromiseKind.weekly) {
    return _weeklyProgress(promise, answers, todayIndex, lastIndex, length);
  }

  var kept = 0, missed = 0, graceUsed = 0, streak = 0, best = 0;
  final days = <DayMark>[];
  for (var i = 0; i <= lastIndex; i++) {
    final answer = answers[i];
    if (i > todayIndex) {
      days.add(DayMark.future);
      continue;
    }
    final isOpenDay = i == todayIndex || i == todayIndex - 1;
    if (answer == 'kept') {
      kept++;
      streak++;
      best = max(best, streak);
      days.add(DayMark.kept);
    } else if (answer == null && isOpenDay) {
      days.add(DayMark.open);
    } else {
      // 'missed', or an old day nobody answered.
      missed++;
      if (graceUsed < graceAllowance) {
        graceUsed++;
        days.add(DayMark.grace);
      } else {
        streak = 0;
        days.add(DayMark.missed);
      }
    }
  }
  final inRun = length == null || todayIndex < length;
  final yesterdayIndex = todayIndex - 1;
  final finished =
      length != null &&
      (todayIndex >= length ||
          (todayIndex == length - 1 &&
              answers[todayIndex] != null &&
              (length < 2 || answers[yesterdayIndex] != null)));
  return PromiseProgress(
    dayNumber: length == null ? todayIndex + 1 : min(todayIndex + 1, length),
    length: length,
    kept: kept,
    missed: missed,
    graceAllowance: graceAllowance,
    graceUsed: graceUsed,
    streak: streak,
    best: best,
    today: inRun ? answers[todayIndex] : null,
    yesterdayOpen:
        yesterdayIndex >= 0 &&
        yesterdayIndex <= lastIndex &&
        answers[yesterdayIndex] == null,
    finished: finished,
    days: days,
  );
}

/// A weekly promise: each 7-day block from the start is a week; a week
/// counts when its done days reach the target. Days not done are rest, never
/// missed, so nothing is forgiven or lost day to day.
PromiseProgress _weeklyProgress(
  PromiseRow promise,
  Map<int, String> answers,
  int todayIndex,
  int lastIndex,
  int? length,
) {
  final target = max(1, min(7, promise.target ?? 3));
  final days = <DayMark>[];
  var kept = 0;
  for (var i = 0; i <= lastIndex; i++) {
    if (i > todayIndex) {
      days.add(DayMark.future);
    } else if (answers[i] == 'kept') {
      kept++;
      days.add(DayMark.kept);
    } else {
      days.add(i == todayIndex ? DayMark.open : DayMark.rest);
    }
  }
  final week = todayIndex ~/ 7;
  int doneIn(int w) => [
    for (var i = w * 7; i < w * 7 + 7 && i <= todayIndex; i++)
      if (answers[i] == 'kept') i,
  ].length;
  var streak = 0, best = 0, run = 0;
  for (var w = 0; w < week; w++) {
    run = doneIn(w) >= target ? run + 1 : 0;
    best = max(best, run);
  }
  streak = run;
  final weekDone = doneIn(week);
  if (weekDone >= target) {
    streak++;
    best = max(best, streak);
  }
  final inRun = length == null || todayIndex < length;
  return PromiseProgress(
    dayNumber: length == null ? todayIndex + 1 : min(todayIndex + 1, length),
    length: length,
    kept: kept,
    missed: 0,
    graceAllowance: 0,
    graceUsed: 0,
    streak: streak,
    best: best,
    today: inRun ? answers[todayIndex] : null,
    yesterdayOpen: false,
    finished: length != null && todayIndex >= length,
    days: days,
    weekDone: weekDone,
    weekTarget: target,
  );
}

/// A promise with its check-ins and computed progress.
class PromiseView {
  const PromiseView(this.promise, this.checkIns, this.progress);
  final PromiseRow promise;
  final List<PromiseCheckInRow> checkIns;
  final PromiseProgress progress;
  String get id => promise.id;
  String get title => promise.title;
  bool get isActive => promise.status == 'active';
  PromiseKind get kind => PromiseKind.from(promise.kind);
}

/// Where daily nudges go. The app uses device notifications; tests pass a
/// fake.
abstract class PromiseNudger {
  Future<void> schedule(
    int id,
    String title,
    String body,
    DateTime at, {
    String? promiseId,
  });
  Future<void> cancel(int id);
}

/// Suggested lengths, in the order the create sheet shows them.
const promiseLengths = <int?>[7, 21, 30, 66, null];

String promiseLengthLabel(int? days) => days == null ? 'Ongoing' : '$days days';

/// The one write path for promises (docs/PRODUCT.md §7: single DAO path).
class PromiseService {
  /// Optional safe-label resolver so lock-screen notifications show a
  /// promise's code word instead of its raw private text.
  final String Function(PromiseView view)? safeTitleOf;

  PromiseService(
    this.db, {
    DateTime Function()? clock,
    this.nudger,
    this.safeTitleOf,
  }) : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() clock;
  final PromiseNudger? nudger;

  /// A random version-4 UUID.
  static String newId() => newUuid();

  /// A stable notification id for a promise's nudge.
  static int nudgeId(String promiseId) =>
      880000 + (promiseId.hashCode & 0x7fffffff) % 100000;

  // ── Reads ──────────────────────────────────────────────────────────────

  /// Every promise that isn't deleted, oldest first, updating whenever a
  /// promise or a check-in changes.
  Stream<List<PromiseView>> watchAll() => db
      .customSelect(
        // A unique statement: drift shares streams by SQL text alone, so a
        // plain 'SELECT 1' here would merge with other features' change
        // streams and miss this feature's writes.
        'SELECT 1 AS promise_changes',
        readsFrom: {db.promiseTable, db.promiseCheckInTable},
      )
      .watch()
      .asyncMap((_) => loadAll());

  Future<List<PromiseView>> loadAll() async {
    final rows =
        await (db.select(db.promiseTable)
              ..where((p) => p.deletedAt.isNull())
              ..orderBy([(p) => OrderingTerm.asc(p.createdAt)]))
            .get();
    final checks = await (db.select(
      db.promiseCheckInTable,
    )..where((c) => c.deletedAt.isNull())).get();
    final now = clock();
    return [
      for (final p in rows)
        () {
          final mine = checks.where((c) => c.promiseId == p.id).toList();
          return PromiseView(p, mine, promiseProgress(p, mine, now));
        }(),
    ];
  }

  Future<PromiseView?> get(String id) async {
    final p = await (db.select(
      db.promiseTable,
    )..where((r) => r.id.equals(id) & r.deletedAt.isNull())).getSingleOrNull();
    if (p == null) return null;
    final checks = await (db.select(
      db.promiseCheckInTable,
    )..where((c) => c.promiseId.equals(id) & c.deletedAt.isNull())).get();
    return PromiseView(p, checks, promiseProgress(p, checks, clock()));
  }

  // ── Writes ─────────────────────────────────────────────────────────────

  /// Makes a promise starting on [startDay] (today by default). Only [title] is needed.
  Future<String> create({
    required String title,
    DateTime? startDay,
    int? lengthDays = 21,
    int? nudgeMinute,
    String? why,
    PromiseKind kind = PromiseKind.daily,
    int? target,
    int? gracePerWeek,
  }) async {
    final t = _cleanTitle(title);
    if (kind == PromiseKind.weekly &&
        (target == null || target < 1 || target > 7)) {
      throw ArgumentError('Choose 1 to 7 times a week.');
    }
    _checkLength(lengthDays);
    _checkNudge(nudgeMinute);
    final now = clock();
    final id = newId();
    await db
        .into(db.promiseTable)
        .insert(
          PromiseTableCompanion.insert(
            id: id,
            title: t,
            why: Value(_clean(why)),
            startDay: dayOf(startDay ?? now),
            lengthDays: Value(lengthDays),
            nudgeMinute: Value(nudgeMinute),
            kind: Value(kind == PromiseKind.daily ? null : kind.name),
            target: Value(kind == PromiseKind.weekly ? target : null),
            gracePerWeek: Value(gracePerWeek?.clamp(0, 2)),
            createdAt: now,
            updatedAt: now,
          ),
        );
    await syncNudge(id);
    return id;
  }

  Future<void> edit(
    String id, {
    String? title,
    Value<DateTime> startDay = const Value.absent(),
    Value<String?> why = const Value.absent(),
    Value<int?> nudgeMinute = const Value.absent(),
    Value<int?> lengthDays = const Value.absent(),
  }) async {
    if (lengthDays.present) _checkLength(lengthDays.value);
    if (nudgeMinute.present) _checkNudge(nudgeMinute.value);
    await (db.update(db.promiseTable)..where((p) => p.id.equals(id))).write(
      PromiseTableCompanion(
        title: title == null ? const Value.absent() : Value(_cleanTitle(title)),
        startDay: startDay.present
            ? Value(dayOf(startDay.value))
            : const Value.absent(),
        why: why.present ? Value(_clean(why.value)) : const Value.absent(),
        nudgeMinute: nudgeMinute,
        lengthDays: lengthDays,
        updatedAt: Value(clock()),
      ),
    );
    await syncNudge(id);
  }

  /// Atomically merges 2 or more promises into a single new promise:
  /// - Copies check-in history day by day (`kept` wins over `missed`).
  /// - Soft-deletes the old source promises and cancels their notifications.
  Future<String> mergePromises({
    required List<String> sourceIds,
    required String title,
    required DateTime startDay,
    int? lengthDays,
    int? nudgeMinute,
    String? why,
  }) async {
    final ids = sourceIds.toSet().toList();
    if (ids.length < 2) {
      throw ArgumentError('Pick at least 2 promises to merge.');
    }
    final t = _cleanTitle(title);
    _checkLength(lengthDays);
    _checkNudge(nudgeMinute);
    final now = clock();
    final newIdVal = newId();

    await db.transaction(() async {
      final checks = await (db.select(
        db.promiseCheckInTable,
      )..where((c) => c.promiseId.isIn(ids) & c.deletedAt.isNull())).get();

      // Deduplicate per day: 'kept' always wins over 'missed'.
      final byDay = <DateTime, PromiseCheckInRow>{};
      for (final c in checks) {
        final d = dayOf(c.day);
        final prev = byDay[d];
        if (prev == null || (prev.result != 'kept' && c.result == 'kept')) {
          byDay[d] = c;
        }
      }

      await db
          .into(db.promiseTable)
          .insert(
            PromiseTableCompanion.insert(
              id: newIdVal,
              title: t,
              why: Value(_clean(why)),
              startDay: dayOf(startDay),
              lengthDays: Value(lengthDays),
              nudgeMinute: Value(nudgeMinute),
              createdAt: now,
              updatedAt: now,
            ),
          );

      for (final entry in byDay.entries) {
        await db
            .into(db.promiseCheckInTable)
            .insert(
              PromiseCheckInTableCompanion.insert(
                id: newId(),
                promiseId: newIdVal,
                day: entry.key,
                result: entry.value.result,
                reason: Value(entry.value.reason),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }

      // Soft-delete old source promises & their check-ins so nothing clashes.
      await (db.update(
        db.promiseTable,
      )..where((p) => p.id.isIn(ids))).write(
        PromiseTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await (db.update(
        db.promiseCheckInTable,
      )..where((c) => c.promiseId.isIn(ids) & c.deletedAt.isNull())).write(
        PromiseCheckInTableCompanion(
          updatedAt: Value(now),
          deletedAt: Value(now),
        ),
      );
    });

    final n = nudger;
    if (n != null) {
      for (final oldId in ids) {
        await n.cancel(nudgeId(oldId));
      }
    }
    await syncNudge(newIdVal);
    return newIdVal;
  }

  /// Answers [day] (today by default) with 'kept' or 'missed'. Answering
  /// again replaces the answer. Only today and yesterday can be answered.
  Future<void> checkIn(
    String id,
    String result, {
    DateTime? day,
    String? reason,
  }) async {
    if (result != 'kept' && result != 'missed') {
      throw ArgumentError('Answer kept or missed.');
    }
    final now = clock();
    final d = dayOf(day ?? now);
    final age = _daysBetween(d, now);
    if (age < 0 || age > 1) {
      throw ArgumentError('Only today or yesterday can be answered.');
    }
    final promise = await (db.select(
      db.promiseTable,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (promise == null || promise.deletedAt != null) {
      throw ArgumentError('This promise no longer exists.');
    }
    if (d.isBefore(dayOf(promise.startDay))) {
      throw ArgumentError('That day is before this promise started.');
    }
    await db.transaction(() async {
      final existing =
          await (db.select(db.promiseCheckInTable)
                ..where((c) => c.promiseId.equals(id) & c.day.equals(d)))
              .getSingleOrNull();
      if (existing == null) {
        await db
            .into(db.promiseCheckInTable)
            .insert(
              PromiseCheckInTableCompanion.insert(
                id: newId(),
                promiseId: id,
                day: d,
                result: result,
                reason: Value(result == 'missed' ? reason : null),
                createdAt: now,
                updatedAt: now,
              ),
            );
      } else {
        await (db.update(
          db.promiseCheckInTable,
        )..where((c) => c.id.equals(existing.id))).write(
          PromiseCheckInTableCompanion(
            result: Value(result),
            reason: Value(result == 'missed' ? reason : null),
            updatedAt: Value(now),
            deletedAt: const Value(null),
          ),
        );
      }
    });
    await _finishIfDone(id);
    await syncNudge(id);
  }

  /// Adds why a day was missed, after the fact.
  Future<void> setMissReason(String id, DateTime day, String reason) =>
      (db.update(db.promiseCheckInTable)..where(
            (c) =>
                c.promiseId.equals(id) &
                c.day.equals(dayOf(day)) &
                c.result.equals('missed'),
          ))
          .write(
            PromiseCheckInTableCompanion(
              reason: Value(reason),
              updatedAt: Value(clock()),
            ),
          );

  /// Takes back an answer (Undo).
  Future<void> clearCheckIn(String id, DateTime day) async {
    final now = clock();
    await (db.update(
      db.promiseCheckInTable,
    )..where((c) => c.promiseId.equals(id) & c.day.equals(dayOf(day)))).write(
      PromiseCheckInTableCompanion(
        updatedAt: Value(now),
        deletedAt: Value(now),
      ),
    );
    // An undone last-day answer reopens the promise.
    final view = await get(id);
    if (view != null &&
        view.promise.status == 'done' &&
        !view.progress.finished) {
      await _setStatus(id, 'active', ended: null);
    }
    await syncNudge(id);
  }

  /// Ends a promise early. Nothing is deleted; it moves to Past.
  Future<void> release(String id) async {
    await _setStatus(id, 'released', ended: clock());
    await nudger?.cancel(nudgeId(id));
  }

  /// Brings a released or finished promise back to active.
  Future<void> reopen(String id) async {
    await _setStatus(id, 'active', ended: null);
    await syncNudge(id);
  }

  /// Starts the same promise again from today, as a new run.
  Future<String> renew(String id) async {
    final old = await get(id);
    if (old == null) throw ArgumentError('This promise no longer exists.');
    if (old.isActive) await _setStatus(id, 'done', ended: clock());
    await nudger?.cancel(nudgeId(id));
    return create(
      title: old.promise.title,
      lengthDays: old.promise.lengthDays,
      nudgeMinute: old.promise.nudgeMinute,
      why: old.promise.why,
      kind: old.kind,
      target: old.promise.target,
      gracePerWeek: old.promise.gracePerWeek,
    );
  }

  /// Soft-deletes a promise and its check-ins and cancels its nudge.
  /// Returns the deletion time, which [restore] needs for Undo.
  Future<DateTime> delete(String id) async {
    final now = clock();
    await db.transaction(() async {
      await (db.update(db.promiseTable)..where((p) => p.id.equals(id))).write(
        PromiseTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await (db.update(
        db.promiseCheckInTable,
      )..where((c) => c.promiseId.equals(id) & c.deletedAt.isNull())).write(
        PromiseCheckInTableCompanion(
          updatedAt: Value(now),
          deletedAt: Value(now),
        ),
      );
    });
    await nudger?.cancel(nudgeId(id));
    return now;
  }

  /// Undo for [delete].
  Future<void> restore(String id, DateTime deletedAt) async {
    final now = clock();
    await db.transaction(() async {
      await (db.update(db.promiseTable)..where((p) => p.id.equals(id))).write(
        PromiseTableCompanion(
          updatedAt: Value(now),
          deletedAt: const Value(null),
        ),
      );
      await (db.update(db.promiseCheckInTable)..where(
            (c) => c.promiseId.equals(id) & c.deletedAt.equals(deletedAt),
          ))
          .write(
            PromiseCheckInTableCompanion(
              updatedAt: Value(now),
              deletedAt: const Value(null),
            ),
          );
    });
    await syncNudge(id);
  }

  /// Schedules the next nudge: today at the nudge time if today is still
  /// unanswered and the time is ahead, otherwise the next day in the run.
  Future<void> syncNudge(String id) async {
    final n = nudger;
    if (n == null) return;
    final view = await get(id);
    final minute = view?.promise.nudgeMinute;
    await n.cancel(nudgeId(id));
    if (view == null || !view.isActive || minute == null) return;
    final now = clock();
    final today = dayOf(now);
    DateTime at(DateTime day) =>
        day.add(Duration(hours: minute ~/ 60, minutes: minute % 60));
    var next = at(today);
    if (view.progress.answeredToday || !next.isAfter(now)) {
      next = at(today.add(const Duration(days: 1)));
    }
    final length = view.promise.lengthDays;
    if (length != null && _daysBetween(view.promise.startDay, next) >= length) {
      return;
    }
    final safeTitle = safeTitleOf != null
        ? safeTitleOf!(view)
        : view.promise.title;
    await n.schedule(
      nudgeId(id),
      safeTitle,
      'Quiet night review — did you stay true today?',
      next,
      promiseId: id,
    );
  }

  /// Re-schedules every active promise's nudge (app start).
  Future<void> syncAllNudges() async {
    final rows = await (db.select(
      db.promiseTable,
    )..where((p) => p.deletedAt.isNull() & p.status.equals('active'))).get();
    for (final p in rows) {
      await syncNudge(p.id);
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────────

  Future<void> _finishIfDone(String id) async {
    final view = await get(id);
    if (view != null && view.isActive && view.progress.finished) {
      await _setStatus(id, 'done', ended: clock());
    }
  }

  Future<void> _setStatus(
    String id,
    String status, {
    required DateTime? ended,
  }) => (db.update(db.promiseTable)..where((p) => p.id.equals(id))).write(
    PromiseTableCompanion(
      status: Value(status),
      endedAt: Value(ended),
      updatedAt: Value(clock()),
    ),
  );

  static String _cleanTitle(String title) {
    var t = title.trim().replaceAll(RegExp(r'\s+'), ' ');
    t = t.replaceFirst(
      RegExp(r'^i\s+promise\s+(?:to\s+|that\s+)?', caseSensitive: false),
      '',
    );
    if (t.isEmpty || t.length > 140) {
      throw ArgumentError('Write your promise in 1–140 characters.');
    }
    return t[0].toUpperCase() + t.substring(1);
  }

  static String? _clean(String? v) {
    final t = v?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  static void _checkLength(int? days) {
    if (days != null && (days < 1 || days > 365)) {
      throw ArgumentError('Choose 1 to 365 days, or ongoing.');
    }
  }

  static void _checkNudge(int? minute) {
    if (minute != null && (minute < 0 || minute >= 1440)) {
      throw ArgumentError('Choose a time in the day.');
    }
  }
}
