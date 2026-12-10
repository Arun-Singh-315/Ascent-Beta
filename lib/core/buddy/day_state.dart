import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import '../utils/uuid.dart';
import 'buddy_plans.dart';
import 'buddy_pulse.dart';

/// What a day was when it didn't go to plan. [ok] is "I'm on it": the person
/// answered and the plan stays.
enum DayKind {
  fever('Down with fever'),
  unwell('Not feeling well'),
  tired('Low on energy'),
  busy('Something came up'),
  off('Just a day off'),
  ok('On it');

  const DayKind(this.label);
  final String label;

  bool get isRest => this != ok;
  bool get isSick => this == fever || this == unwell;

  static DayKind of(String name) =>
      values.where((k) => k.name == name).firstOrNull ?? off;
}

extension DayStateView on DayStateRow {
  DayKind get what => DayKind.of(kind);

  /// A rest day that is still on.
  bool get resting => what.isRest && endedAt == null;

  Map<int, DateTime> get movedTasks => {
    for (final e in ((jsonDecode(moved) as Map)['tasks'] as Map? ?? {}).entries)
      int.parse(e.key as String): DateTime.parse(e.value as String),
  };

  Map<String, List<int>> get movedSteps => {
    for (final e in ((jsonDecode(moved) as Map)['plans'] as Map? ?? {}).entries)
      e.key as String: [for (final id in e.value as List) id as int],
  };
}

/// "Get well soon, Arun": Buddy's first line on a rest day.
String restTitle(DayKind kind, String name) {
  final who = name.trim().isEmpty ? '' : ', ${name.trim().split(' ').first}';
  return switch (kind) {
    DayKind.fever || DayKind.unwell => 'Get well soon$who',
    DayKind.tired => 'Rest up$who',
    DayKind.busy => 'Go handle it$who',
    DayKind.off || DayKind.ok => 'Enjoy your day off$who',
  };
}

/// "4 things moved to tomorrow. Reminders are quiet."
String restDetail(DayKind kind, int moved) => [
  if (moved > 0) '$moved ${moved == 1 ? 'thing' : 'things'} moved to tomorrow.',
  kind.isSick
      ? 'Only medicine and your own reminders will ring.'
      : 'Plan reminders are quiet today.',
].join(' ');

/// Understands "I'm down with fever", "not feeling well", "taking the day
/// off". Null for anything else, including things to do ("buy fever
/// medicine") and other people ("mom has fever").
DayKind? feelingIn(String said) {
  final s = said.toLowerCase().replaceAll('’', "'").trim();
  if (s.isEmpty || s.endsWith('?') || s.split(RegExp(r'\s+')).length > 14) {
    return null;
  }
  bool has(String p) => RegExp(p).hasMatch(s);
  if (has(
    r'\b(remind|call|buy|get|ask|book|order|idea|mom|mum|dad|he|she|they|his|her|wife|husband|son|daughter|yesterday|tomorrow|next week|last)\b',
  )) {
    return null;
  }
  if (has(r"\b(no|don't have|without) (a )?fever\b")) return null;
  if (has(
    r"^(fever|flu)( today)?$|\b(i have|i've|i got|got|having|running|down with|i'm down with)\b.*\b(fever|flu|viral)\b",
  )) {
    return DayKind.fever;
  }
  if (has(
    r"\b(not feeling (well|good)|not well|unwell|feeling (sick|ill)|i'?m (so )?(sick|ill)|i am (sick|ill)|food poisoning|i have (a )?(bad )?(migraine|headache|cold))\b",
  )) {
    return DayKind.unwell;
  }
  if (has(
    r"\b(exhausted|no energy|low on energy|feeling low|so tired|too tired)\b",
  )) {
    return DayKind.tired;
  }
  if (has(
    r"\b(day off today|today off|today is off|take (today|the day) off|taking (today|the day|a day) off)\b",
  )) {
    return DayKind.off;
  }
  return null;
}

/// Things that passed one after another with no sign of the person.
@immutable
class DaySlip {
  const DaySlip(this.missed, this.at);
  final List<PulseTask> missed;

  /// When it became clear (the last needed miss plus its grace).
  final DateTime at;

  /// "“Wake up” and 2 more went by."
  String get line {
    final rest = missed.length - 1;
    return '“${missed.first.title}”${rest == 0 ? '' : ' and $rest more'} '
        'went by.';
  }
}

/// How long after its time a thing counts as missed.
const slipGrace = Duration(minutes: 15);

List<PulseTask> _unanswered(Iterable<PulseTask> day, DateTime? lastSign) => [
  for (final t in day)
    if (!t.done &&
        t.at != null &&
        (lastSign == null || t.at!.isAfter(lastSign)))
      t,
]..sort((a, b) => a.at!.compareTo(b.at!));

/// When a day counts as slipped if nothing more is ticked: after the first
/// two timed things when nothing has been done yet, or three in a row since
/// [lastSign] (the last thing done, started, added or answered). Null when there
/// aren't that many. It looks ahead, so alarms can be set to stop and ask
/// even while the app is closed.
DateTime? slipMoment(Iterable<PulseTask> day, DateTime? lastSign) {
  final open = _unanswered(day, lastSign);
  final need = lastSign == null ? 2 : 3;
  return open.length < need ? null : open[need - 1].at!.add(slipGrace);
}

/// The slip at [now], or null while the day is fine.
DaySlip? daySlip(Iterable<PulseTask> day, DateTime? lastSign, DateTime now) {
  final at = slipMoment(day, lastSign);
  if (at == null || now.isBefore(at)) return null;
  return DaySlip([
    for (final t in _unanswered(day, lastSign))
      if (!t.at!.add(slipGrace).isAfter(now)) t,
  ], at);
}

/// "Wake up", "Get up": nothing to fit in again once the person is here.
bool isWakeUp(String title) => RegExp(
  r'^\s*(wake(\s*-?\s*up)?|get up|rise)\b',
  caseSensitive: false,
).hasMatch(title);

/// One day as Home, the alarms and Buddy see it.
@immutable
class DayPicture {
  const DayPicture({
    required this.day,
    this.tasks = const [],
    this.lastSign,
    this.state,
    this.before,
  });
  final DateTime day;
  final List<PulseTask> tasks;
  final DateTime? lastSign;

  /// This day's answer, and the day before's.
  final DayStateRow? state, before;

  bool get resting => state?.resting ?? false;

  DaySlip? slip(DateTime now) => resting ? null : daySlip(tasks, lastSign, now);

  /// Alarms about the plan stop from here until midnight. Null: they ring.
  DateTime? get quietFrom => resting ? day : slipMoment(tasks, lastSign);

  /// Whether a plan alarm at [at] on this day stays silent.
  bool holds(DateTime at) {
    final from = quietFrom;
    return from != null &&
        !at.isBefore(from) &&
        at.isBefore(DateTime(day.year, day.month, day.day + 1));
  }

  /// The morning after a sick day, before anything has happened.
  bool askBetter(DateTime now) =>
      state == null &&
      lastSign == null &&
      now.hour >= 5 &&
      now.hour < 14 &&
      (before?.resting ?? false) &&
      before!.what.isSick;
}

/// What re-planning did, with everything Undo needs.
class DayReplan {
  const DayReplan(this.note, this.undo);
  final String note;
  final Future<void> Function() undo;
}

/// The one write path for how a day went (CLAUDE.md §2.10, §7).
class DayStates {
  DayStates(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() clock;

  static DateTime _d0(DateTime t) => DateTime(t.year, t.month, t.day);
  static bool _timed(DateTime d) => d.hour != 0 || d.minute != 0;

  Future<DayStateRow?> forDay(DateTime day) =>
      (db.select(db.dayStateTable)
            ..where((s) => s.day.equals(_d0(day)) & s.deletedAt.isNull())
            ..limit(1))
          .getSingleOrNull();

  /// Every rest day, for the calendar.
  Stream<List<DayStateRow>> watchRestDays() =>
      (db.select(db.dayStateTable)
            ..where(
              (s) =>
                  s.deletedAt.isNull() & s.kind.equals(DayKind.ok.name).not(),
            )
            ..orderBy([(s) => OrderingTerm.desc(s.day)]))
          .watch();

  Future<DayStateRow> _write(
    DateTime day,
    DayKind kind, {
    String moved = '{}',
  }) async {
    final now = clock();
    final had = await forDay(day);
    final row = DayStateRow(
      id: had?.id ?? newUuid(),
      day: _d0(day),
      kind: kind.name,
      moved: moved,
      createdAt: had?.createdAt ?? now,
      updatedAt: now,
    );
    await db
        .into(db.dayStateTable)
        .insertOnConflictUpdate(row.toCompanion(false));
    return row;
  }

  /// "I'm on it": counts as a sign of life from now, so alarms ring again.
  /// A rest day that was ended stays a rest day in the calendar.
  Future<void> answer() async {
    final now = clock();
    final had = await forDay(now);
    if (had != null && had.what.isRest) {
      await (db.update(
        db.dayStateTable,
      )..where((s) => s.id.equals(had.id))).write(
        DayStateTableCompanion(endedAt: Value(now), updatedAt: Value(now)),
      );
    } else {
      await _write(now, DayKind.ok);
    }
  }

  /// Marks today a rest day and moves what's still open to tomorrow, at the
  /// same time of day. Routine, finished and earlier days' things stay.
  Future<DayStateRow> takeOff(DayKind kind) => db.transaction(() async {
    final now = clock();
    final today = _d0(now);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final before = await forDay(today);
    final open = (await picture(today)).tasks.where((t) => !t.done);
    final moved = await db.taskDao.moveManyToDay([
      for (final t in open) t.id,
    ], tomorrow);
    final store = BuddyPlans(db, clock: clock);
    final steps = <String, List<int>>{};
    for (final row in await store.between(today, tomorrow)) {
      final mine = [
        for (final s in (await store.live(row)).steps)
          if (moved.containsKey(s.taskId)) s.taskId!,
      ];
      for (final id in mine) {
        await store.skipStep(row.id, id);
      }
      if (mine.isNotEmpty) steps[row.id] = mine;
    }
    return _write(
      today,
      kind,
      moved: jsonEncode({
        'tasks': {
          for (final e in {...?before?.movedTasks, ...moved}.entries)
            '${e.key}': e.value.toIso8601String(),
        },
        'plans': {...?before?.movedSteps, ...steps},
      }),
    );
  });

  /// Notes a rest day in the calendar without touching its things.
  Future<DayStateRow> record(DateTime day, DayKind kind) async =>
      _write(day, kind, moved: (await forDay(day))?.moved ?? '{}');

  /// Changes only the reason.
  Future<void> rename(String id, DayKind kind) =>
      (db.update(db.dayStateTable)..where((s) => s.id.equals(id))).write(
        DayStateTableCompanion(
          kind: Value(kind.name),
          updatedAt: Value(clock()),
        ),
      );

  /// Puts back what [takeOff] moved. Anything finished, deleted or moved
  /// again since then is left alone.
  Future<void> _bringBack(DayStateRow row) async {
    final back = <int, DateTime>{};
    final next = DateTime(row.day.year, row.day.month, row.day.day + 1);
    for (final e in row.movedTasks.entries) {
      final t = await db.taskDao.getTaskById(e.key);
      if (t == null || t.actualCompletedDate != null || t.isArchived) continue;
      if (t.plannedDate == null || _d0(t.plannedDate!) != next) continue;
      back[e.key] = e.value;
    }
    await db.taskDao.restorePlannedDays(back);
    for (final e in row.movedSteps.entries) {
      await BuddyPlans(
        db,
        clock: clock,
      ).unskipSteps(e.key, e.value.where(back.containsKey).toSet());
    }
  }

  /// Undo of [takeOff] or [record], and "Remove" in the calendar. Things
  /// come back only while the day is still today.
  Future<void> remove(DayStateRow row) => db.transaction(() async {
    final now = clock();
    if (row.day == _d0(now) && row.endedAt == null) await _bringBack(row);
    await (db.update(
      db.dayStateTable,
    )..where((s) => s.id.equals(row.id))).write(
      DayStateTableCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  });

  /// Undo of [remove] for a day that only holds a record.
  Future<void> restore(DayStateRow row) => db
      .into(db.dayStateTable)
      .insertOnConflictUpdate(
        row.copyWith(updatedAt: clock()).toCompanion(false),
      );

  /// "I feel better": today's things come back and are fitted in from now.
  Future<DayReplan> feelBetter() async {
    final row = await forDay(clock());
    if (row != null && row.resting) {
      await db.transaction(() => _bringBack(row));
    }
    final plan = await replan();
    return row == null
        ? plan
        : DayReplan(plan.note, () async {
            await plan.undo();
            await takeOff(row.what);
          });
  }

  /// "Replan from now": what went by today gets new times around what's
  /// still to come. Waking up isn't re-planned: they're up.
  Future<DayReplan> replan() async {
    final now = clock();
    final before = await forDay(now);
    final brain = BuddyBrain(db, clock: clock);
    final missed = [
      for (final t in (await picture(now)).tasks)
        if (!t.done && t.at != null && t.at!.isBefore(now)) t,
    ]..sort((a, b) => a.at!.compareTo(b.at!));
    final undos = <Future<void> Function()>[];
    final refit = <int>[];
    for (final t in missed) {
      if (!isWakeUp(t.title)) {
        refit.add(t.id);
        continue;
      }
      final done = await db.taskDao.completeWithUndo(t.id);
      if (done != null) {
        undos.add(() => db.taskDao.undoCompletion(done));
      } else {
        // A timed one can't be ticked: it's tomorrow's again.
        final moved = await db.taskDao.moveManyToDay([
          t.id,
        ], DateTime(now.year, now.month, now.day + 1));
        undos.add(() => db.taskDao.restorePlannedDays(moved));
      }
    }
    final times = refit.isEmpty
        ? const <int, DateTime>{}
        : await brain.proposeTimes(refit);
    final old = await brain.applyTimes(times);
    await answer();
    final placed = [
      for (final e in times.entries)
        if (old.containsKey(e.key)) e.value,
    ]..sort();
    final String note;
    if (placed.isEmpty) {
      note = 'You’re set from here. Reminders are back on.';
    } else {
      final first = placed.first;
      final day = _d0(first) == _d0(now) ? '' : 'tomorrow ';
      note =
          'Moved ${placed.length} ${placed.length == 1 ? 'thing' : 'things'}, '
          'first $day'
          'at ${DateFormat('h:mm a').format(first).toLowerCase()}';
    }
    return DayReplan(note, () async {
      await brain.undoTimes(old);
      for (final u in undos) {
        await u();
      }
      final row = await forDay(now);
      if (before != null) {
        await db
            .into(db.dayStateTable)
            .insertOnConflictUpdate(before.toCompanion(false));
      } else if (row != null) {
        await (db.delete(
          db.dayStateTable,
        )..where((s) => s.id.equals(row.id))).go();
      }
    });
  }

  /// [day] as it stands: its things, the last sign of the person and what
  /// they said about it.
  Future<DayPicture> picture(DateTime day) async {
    final start = _d0(day);
    final end = DateTime(day.year, day.month, day.day + 1);
    final hidden = await BuddyBrain(db, clock: clock).doseTasks();
    final rows =
        await (db.select(db.taskTable)..where(
              (t) =>
                  t.isArchived.equals(false) &
                  t.isDailyStanding.equals(false) &
                  t.plannedDate.isBiggerOrEqualValue(start) &
                  t.plannedDate.isSmallerThanValue(end),
            ))
            .get();
    final finished =
        await (db.select(db.taskTable)..where(
              (t) =>
                  t.actualCompletedDate.isBiggerOrEqualValue(start) &
                  t.actualCompletedDate.isSmallerThanValue(end),
            ))
            .get();
    final sessions =
        await (db.select(db.timeSessionTable)..where(
              (s) =>
                  s.startedAt.isBiggerOrEqualValue(start) &
                  s.startedAt.isSmallerThanValue(end),
            ))
            .get();
    // Adding something today means they're here. Routines add their own.
    final o = db.planOccurrenceTable;
    final added =
        await (db.select(db.taskTable)..where(
              (t) =>
                  t.createdAt.isBiggerOrEqualValue(start) &
                  t.createdAt.isSmallerThanValue(end) &
                  notExistsQuery(
                    db.select(o)..where((x) => x.linkedTaskId.equalsExp(t.id)),
                  ),
            ))
            .get();
    final state = await forDay(start);
    final now = clock();
    DateTime? sign;
    void saw(DateTime? at) {
      if (at != null && (sign == null || at.isAfter(sign!))) sign = at;
    }

    for (final t in finished) {
      if (!hidden.contains(t.id)) saw(t.actualCompletedDate);
    }
    for (final t in added) {
      if (!hidden.contains(t.id)) saw(t.createdAt);
    }
    for (final s in sessions) {
      saw(s.status == 'running' ? now : s.endedAt ?? s.startedAt);
    }
    if (state != null) saw(state.endedAt ?? state.updatedAt);
    return DayPicture(
      day: start,
      tasks: [
        for (final t in rows)
          if (!hidden.contains(t.id))
            PulseTask(
              id: t.id,
              title: t.title.trim(),
              at: _timed(t.plannedDate!) ? t.plannedDate : null,
              minutes: t.estimatedMinutes,
              done: t.actualCompletedDate != null,
            ),
      ],
      lastSign: sign,
      state: state,
      before: await forDay(DateTime(day.year, day.month, day.day - 1)),
    );
  }
}

final dayStatesProvider = Provider<DayStates>(
  (ref) => DayStates(ref.watch(databaseProvider)),
);

/// Today, kept fresh as things are ticked, started or answered.
final dayPictureProvider = StreamProvider.autoDispose<DayPicture>((ref) async* {
  final db = ref.watch(databaseProvider);
  final store = ref.watch(dayStatesProvider);
  yield await store.picture(store.clock());
  await for (final _ in db.tableUpdates(
    TableUpdateQuery.onAllTables([
      db.taskTable,
      db.timeSessionTable,
      db.dayStateTable,
    ]),
  )) {
    yield await store.picture(store.clock());
  }
});

/// Rest days by date (year × 10000 + month × 100 + day), for the calendar.
final restDaysProvider = StreamProvider.autoDispose<Map<int, DayStateRow>>(
  (ref) => ref
      .watch(dayStatesProvider)
      .watchRestDays()
      .map(
        (rows) => {
          for (final r in rows)
            r.day.year * 10000 + r.day.month * 100 + r.day.day: r,
        },
      ),
);
