import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../database/app_database.dart';
import '../occurrences/occurrence.dart' as occ;
import 'buddy_follow_ups.dart';

/// How long after its time a thing counts as missed.
const slipGrace = Duration(minutes: 15);

/// A to-do as the buddy sees it.
@immutable
class PulseTask {
  const PulseTask({
    required this.id,
    required this.title,
    this.at,
    this.minutes,
    this.done = false,
    this.daysLate = 0,
  });
  final int id;
  final String title;

  /// Its time today, when it has one.
  final DateTime? at;
  final int? minutes;
  final bool done;

  /// From an earlier day and still open.
  final int daysLate;
  int get length => minutes ?? 30;
}

@immutable
class PulseDose {
  const PulseDose(this.name, this.at, {this.taken = false});
  final String name;
  final DateTime at;
  final bool taken;
}

/// Everything the buddy notices about today, read from the phone only.
@immutable
class BuddyPulse {
  const BuddyPulse({
    required this.now,
    this.tasks = const [],
    this.doses = const [],
    this.waterMl = 0,
    this.waterGoal = 2000,
    this.followUps = const [],
  });
  final DateTime now;
  final List<PulseTask> tasks;
  final List<PulseDose> doses;
  final int waterMl, waterGoal;

  /// Open follow-ups that are due.
  final List<BuddyFollowUpRow> followUps;

  List<PulseTask> get today => [
    for (final t in tasks)
      if (t.daysLate == 0) t,
  ];
  int get done => today.where((t) => t.done).length;
  int get open => today.where((t) => !t.done).length;

  /// Timed to-dos whose time passed (15 minutes' grace) without being done.
  List<PulseTask> get slipped => [
    for (final t in today)
      if (!t.done && t.at != null && now.isAfter(t.at!.add(slipGrace))) t,
  ];

  /// Open to-dos from earlier days.
  List<PulseTask> get late => [
    for (final t in tasks)
      if (t.daysLate > 0 && !t.done) t,
  ];

  /// Doses more than 30 minutes past their time.
  List<PulseDose> get dosesWaiting => [
    for (final d in doses)
      if (!d.taken && now.isAfter(d.at.add(const Duration(minutes: 30)))) d,
  ];

  PulseTask? get nextUp {
    final upcoming = [
      for (final t in today)
        if (!t.done && t.at != null && !t.at!.isBefore(now)) t,
    ]..sort((a, b) => a.at!.compareTo(b.at!));
    return upcoming.firstOrNull;
  }

  /// What should be in by now, if water is spread over 8 am to 10 pm.
  int get waterExpected {
    final h = now.hour + now.minute / 60;
    final share = ((h - 8) / 14).clamp(0.0, 1.0);
    return (waterGoal * share).round();
  }

  bool get waterBehind =>
      waterGoal > 0 && waterExpected - waterMl >= 500 && waterMl < waterGoal;
}

/// What a nudge is about; each kind has one action.
enum NudgeKind { followUp, slipped, late, dose, water, nextUp, allDone, empty }

@immutable
class BuddyNudge {
  const BuddyNudge(
    this.kind,
    this.title,
    this.detail, {
    this.action,
    this.taskIds = const [],
    this.followUpId,
  });
  final NudgeKind kind;
  final String title, detail;

  /// The button ("Find a time"), or null when there's nothing to do.
  final String? action;
  final List<int> taskIds;
  final String? followUpId;
}

String _n(int n, String one, String many) => '$n ${n == 1 ? one : many}';
String _time(DateTime t) => DateFormat('h:mm a').format(t);
String _l(int ml) => ml < 1000
    ? '$ml ml'
    : '${(ml / 1000).toStringAsFixed(ml % 1000 == 0 ? 0 : 1)} L';

/// The few things worth saying right now, most important first (at most
/// [max]). Kind, never shaming: a miss is "slipped by", with a way back.
List<BuddyNudge> nudgesFor(BuddyPulse p, {int max = 3}) {
  final out = <BuddyNudge>[];
  for (final f in p.followUps) {
    out.add(
      BuddyNudge(
        NudgeKind.followUp,
        'You said you’d: ${f.what}',
        'How did it go?',
        action: 'Done',
        followUpId: f.id,
        taskIds: [?f.taskId],
      ),
    );
  }
  final slipped = p.slipped;
  if (slipped.isNotEmpty) {
    out.add(
      BuddyNudge(
        NudgeKind.slipped,
        slipped.length == 1
            ? '“${slipped.single.title}” slipped by'
            : '${_n(slipped.length, 'thing', 'things')} slipped by',
        'No stress. I can find ${slipped.length == 1 ? 'it' : 'them'} a '
        'new time.',
        action: 'Find a time',
        taskIds: [for (final t in slipped) t.id],
      ),
    );
  }
  final doses = p.dosesWaiting;
  if (doses.isNotEmpty) {
    out.add(
      BuddyNudge(
        NudgeKind.dose,
        doses.length == 1
            ? '${doses.single.name} is waiting'
            : '${_n(doses.length, 'dose', 'doses')} are waiting',
        'Due at ${_time(doses.first.at)}.',
        action: 'Open',
      ),
    );
  }
  final late = p.late;
  if (late.isNotEmpty) {
    out.add(
      BuddyNudge(
        NudgeKind.late,
        '${_n(late.length, 'to-do', 'to-dos')} from earlier days',
        'Bring them to today, or let them go.',
        action: 'Find a time',
        taskIds: [for (final t in late) t.id],
      ),
    );
  }
  if (p.waterBehind) {
    out.add(
      BuddyNudge(
        NudgeKind.water,
        'A glass of water?',
        '${_l(p.waterMl)} of ${_l(p.waterGoal)} so far today.',
        action: 'Add 250 ml',
      ),
    );
  }
  final next = p.nextUp;
  if (next != null && next.at!.difference(p.now).inMinutes <= 90) {
    final mins = next.at!.difference(p.now).inMinutes;
    out.add(
      BuddyNudge(
        NudgeKind.nextUp,
        'Next: ${next.title}',
        mins < 1 ? 'Starting now.' : 'At ${_time(next.at!)}, in $mins min.',
        taskIds: [next.id],
      ),
    );
  }
  if (out.isEmpty) {
    out.add(
      p.today.isEmpty
          ? const BuddyNudge(
              NudgeKind.empty,
              'Nothing planned yet',
              'Tell me about your day and I’ll lay it out.',
              action: 'Plan my day',
            )
          : p.open == 0
          ? BuddyNudge(
              NudgeKind.allDone,
              'All ${_n(p.done, 'thing', 'things')} done today',
              'That’s a good day. Rest counts too.',
            )
          : BuddyNudge(
              NudgeKind.nextUp,
              '${_n(p.open, 'thing', 'things')} left today',
              p.done == 0
                  ? 'Pick the smallest one and start there.'
                  : '${p.done} done already. Keep going.',
            ),
    );
  }
  return out.take(max).toList();
}

/// New times for slipped to-dos: the earliest free gaps from now (rounded
/// up to the quarter hour), between [dayStart] and [dayEnd] o'clock, never
/// on top of something else; what doesn't fit today goes to tomorrow
/// morning. Pure, so it works offline and is easy to check.
Map<int, DateTime> replanSlots(
  List<PulseTask> items,
  List<(DateTime, DateTime)> busy,
  DateTime now, {
  int dayStart = 9,
  int dayEnd = 22,
  int gapMinutes = 10,
}) {
  final taken = [...busy]..sort((a, b) => a.$1.compareTo(b.$1));
  final out = <int, DateTime>{};
  var cursor = DateTime(
    now.year,
    now.month,
    now.day,
    now.hour,
    (now.minute ~/ 15 + 1) * 15,
  );
  for (final item in items) {
    final len = Duration(minutes: item.length);
    var start = cursor;
    for (var guard = 0; guard < 200; guard++) {
      final dayOpen = DateTime(start.year, start.month, start.day, dayStart);
      final dayClose = DateTime(start.year, start.month, start.day, dayEnd);
      if (start.isBefore(dayOpen)) start = dayOpen;
      if (start.add(len).isAfter(dayClose)) {
        start = DateTime(start.year, start.month, start.day + 1, dayStart);
        continue;
      }
      final clash = taken
          .where(
            (b) =>
                start.isBefore(b.$2.add(Duration(minutes: gapMinutes))) &&
                start.add(len).isAfter(b.$1),
          )
          .firstOrNull;
      if (clash == null) break;
      start = clash.$2.add(Duration(minutes: gapMinutes));
    }
    out[item.id] = start;
    taken
      ..add((start, start.add(len)))
      ..sort((a, b) => a.$1.compareTo(b.$1));
  }
  return out;
}

/// Reads the pulse and moves things, against the phone's database.
class BuddyBrain {
  BuddyBrain(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now,
      followUps = BuddyFollowUps(db, clock: clock);
  final AppDatabase db;
  final DateTime Function() clock;
  final BuddyFollowUps followUps;

  static bool _timed(DateTime? d) =>
      d != null && (d.hour != 0 || d.minute != 0);

  /// Ids of the hidden to-dos older doses kept: never the buddy's business.
  Future<Set<int>> doseTasks() async {
    final q = db.selectOnly(db.medicineLogTable)
      ..addColumns([db.medicineLogTable.linkedTaskId])
      ..where(db.medicineLogTable.linkedTaskId.isNotNull());
    return {
      for (final r in await q.get())
        if (r.read(db.medicineLogTable.linkedTaskId) case final int id) id,
    };
  }

  Future<BuddyPulse> pulse() async {
    final now = clock();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final hidden = await doseTasks();
    final rows =
        await (db.select(db.taskTable)..where(
              (t) =>
                  t.isArchived.equals(false) &
                  t.isDailyStanding.equals(false) &
                  t.plannedDate.isSmallerThanValue(tomorrow) &
                  (t.plannedDate.isBiggerOrEqualValue(today) |
                      t.actualCompletedDate.isNull()),
            ))
            .get();
    final tasks = [
      for (final t in rows)
        if (!hidden.contains(t.id))
          PulseTask(
            id: t.id,
            title: t.title.trim(),
            at: _timed(t.plannedDate) && !t.plannedDate!.isBefore(today)
                ? t.plannedDate
                : null,
            minutes: t.estimatedMinutes,
            done: t.actualCompletedDate != null,
            daysLate: t.plannedDate!.isBefore(today)
                ? today.difference(t.plannedDate!).inDays.clamp(1, 999)
                : 0,
          ),
    ];
    final key = DateFormat('yyyy-MM-dd').format(today);
    final logs = await (db.select(
      db.medicineLogTable,
    )..where((l) => l.dateStr.equals(key) & l.skipReason.isNull())).get();
    final meds = {
      for (final m in await (db.select(
        db.medicineTable,
      )..where((m) => m.isActive.equals(true))).get())
        m.id: m.name.trim(),
    };
    final doses = [
      for (final l in logs)
        if (meds[l.medicineId] case final String name)
          if (occ.doseTime(l.dateStr, l.timeSlot) case final DateTime at)
            PulseDose(name, at, taken: l.isTaken),
    ];
    final water = await db.waterDao.getWaterForDate(today);
    final goalRow =
        await (db.select(db.waterGoalTable)
              ..orderBy([(g) => OrderingTerm.desc(g.updatedAt)])
              ..limit(1))
            .getSingleOrNull();
    return BuddyPulse(
      now: now,
      tasks: tasks,
      doses: doses,
      waterMl: water,
      waterGoal: goalRow?.targetMl ?? 2000,
      followUps: await followUps.open(dueBy: now),
    );
  }

  /// New times for [taskIds] (slipped today, or late from earlier days),
  /// around what's already planned today and tomorrow.
  Future<Map<int, DateTime>> proposeTimes(List<int> taskIds) async {
    final p = await pulse();
    final wanted = taskIds.toSet();
    final items = [
      for (final t in p.tasks)
        if (wanted.contains(t.id) && !t.done) t,
    ];
    final now = p.now;
    final today = DateTime(now.year, now.month, now.day);
    final later =
        await (db.select(db.taskTable)..where(
              (t) =>
                  t.isArchived.equals(false) &
                  t.actualCompletedDate.isNull() &
                  t.plannedDate.isBiggerOrEqualValue(today) &
                  t.plannedDate.isSmallerThanValue(
                    today.add(const Duration(days: 3)),
                  ),
            ))
            .get();
    final busy = [
      for (final t in later)
        if (!wanted.contains(t.id) && _timed(t.plannedDate))
          (
            t.plannedDate!,
            t.plannedDate!.add(Duration(minutes: t.estimatedMinutes ?? 30)),
          ),
      for (final d in p.doses)
        if (!d.taken) (d.at, d.at.add(const Duration(minutes: 5))),
    ];
    return replanSlots(items, busy, now);
  }

  /// Moves to-dos to new times. Undated or anytime ones get a date and
  /// time. Returns the old times for Undo ([undoTimes]).
  Future<Map<int, DateTime>> applyTimes(Map<int, DateTime> times) async {
    final timed = <int, DateTime>{};
    final undated = <int, DateTime>{};
    for (final e in times.entries) {
      final t = await db.taskDao.getTaskById(e.key);
      if (t == null) continue;
      (_timed(t.plannedDate) ? timed : undated)[e.key] = e.value;
    }
    final old = await db.taskDao.rescheduleMany(timed);
    for (final e in undated.entries) {
      final t = await db.taskDao.getTaskById(e.key);
      if (t == null || t.actualCompletedDate != null) continue;
      old[e.key] = t.plannedDate ?? DateTime(0);
      await db.taskDao.updateTask(
        TaskTableCompanion(
          id: Value(e.key),
          plannedDate: Value(e.value),
          updatedAt: Value(clock()),
        ),
      );
    }
    return old;
  }

  Future<void> undoTimes(Map<int, DateTime> old) async {
    final timed = <int, DateTime>{};
    for (final e in old.entries) {
      if (_timed(e.value)) {
        timed[e.key] = e.value;
      } else {
        await db.taskDao.updateTask(
          TaskTableCompanion(
            id: Value(e.key),
            plannedDate: Value(e.value.year == 0 ? null : e.value),
            updatedAt: Value(clock()),
          ),
        );
      }
    }
    await db.taskDao.rescheduleMany(timed);
  }
}
