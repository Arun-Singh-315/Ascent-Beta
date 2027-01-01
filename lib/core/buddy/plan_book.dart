import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import 'buddy_plan.dart';
import 'buddy_plan_writer.dart';
import 'buddy_plans.dart';
import 'plan_alerts.dart';
import 'plan_recipe.dart';

/// Puts back what an edit changed.
typedef PlanUndo = Future<void> Function();

/// A repeating part of a plan, which lives on as its own routine.
typedef PlanRoutine = ({String id, String title, String detail});

/// A whole plan as its page shows it: the steps still in it, the ones that
/// moved to another day, its reminders and its routines. Stays readable
/// after the plan is over.
class PlanPage {
  const PlanPage({
    required this.live,
    this.moved = const [],
    this.reminders = const [],
    this.routines = const [],
  });
  final LivePlan live;
  final List<PlanStep> moved;
  final List<Reminder> reminders;
  final List<PlanRoutine> routines;

  String get id => live.id;
  String get title => live.title;

  /// The day it is for.
  DateTime get day => _day(live.row.startsAt);
  int get count => live.total + moved.length + reminders.length;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Where a plan sits in the list.
enum PlanShelf { now, upcoming, paused, past }

/// Pure: paused plans sit on their own shelf, stopped plans go to history,
/// and active plans split into today / coming up / past.
PlanShelf planShelf(LivePlan plan, DateTime now) {
  if (plan.isPaused) return PlanShelf.paused;
  if (plan.isStopped) return PlanShelf.past;
  // A plan of many days runs from its first day to its last.
  if (PlanRecipe.fromJson(plan.plan['recipe']) case final r?) {
    if (_day(r.from).isAfter(_day(now))) return PlanShelf.upcoming;
    return _day(now).isAfter(r.lastDay) ? PlanShelf.past : PlanShelf.now;
  }
  if (_day(plan.row.startsAt).isAfter(_day(now))) return PlanShelf.upcoming;
  return isRecap(plan, now) ? PlanShelf.past : PlanShelf.now;
}

/// Everything you can do to a plan after it's added. Every change returns
/// its Undo, or null when nothing changed.
extension PlanBook on BuddyPlans {
  $BuddyPlanTableTable get _plans => db.buddyPlanTable;

  Future<BuddyPlanRow?> _row(String id) => (db.select(
    _plans,
  )..where((p) => p.id.equals(id) & p.deletedAt.isNull())).getSingleOrNull();

  Future<void> _write(String id, BuddyPlanTableCompanion c) =>
      (db.update(_plans)..where((p) => p.id.equals(id))).write(
        c.copyWith(updatedAt: Value(clock())),
      );

  Future<void> _setReceipt(String id, Map<String, dynamic> receipt) =>
      _write(id, BuddyPlanTableCompanion(receipt: Value(jsonEncode(receipt))));

  /// The whole plan [id], or null when it's gone.
  Future<PlanPage?> page(String id) async {
    final row = await _row(id);
    if (row == null) return null;
    final live = await this.live(row);
    final receipt = live.receipt;
    List<int> ids(String key) => [
      for (final v in (receipt[key] as List? ?? const [])) v as int,
    ];
    final skipped = ids('skipped');
    final reminderIds = ids('reminders');
    final moved = skipped.isEmpty
        ? const <Task>[]
        : await (db.select(db.taskTable)
                ..where((t) => t.id.isIn(skipped))
                ..orderBy([(t) => OrderingTerm.asc(t.plannedDate)]))
              .get();
    final reminders = reminderIds.isEmpty
        ? const <Reminder>[]
        : await (db.select(db.reminderTable)
                ..where((r) => r.id.isIn(reminderIds))
                ..orderBy([(r) => OrderingTerm.asc(r.scheduledAt)]))
              .get();
    // Routines were made in the order the repeating items came.
    final repeating = [
      for (final i in (live.plan['items'] as List? ?? const []))
        if (i is Map &&
            i['kind'] != 'reminder' &&
            '${i['title'] ?? ''}'.trim().isNotEmpty &&
            repeatDays(Map<String, dynamic>.from(i)).isNotEmpty)
          Map<String, dynamic>.from(i),
    ];
    final routines = <PlanRoutine>[
      for (final (n, r) in (receipt['routines'] as List? ?? const []).indexed)
        if (n < repeating.length)
          (
            id: '$r',
            title: repeating[n]['title'] as String,
            detail:
                '${planTimeLabel(repeating[n]['time'] as String?)} · '
                'repeats ${repeatLabel(repeatDays(repeating[n]))}',
          ),
    ];
    return PlanPage(
      live: live,
      moved: [
        for (final t in moved)
          PlanStep(
            title: t.title,
            at: t.plannedDate,
            minutes: t.estimatedMinutes,
            taskId: t.id,
            done: t.actualCompletedDate != null,
          ),
      ],
      reminders: reminders,
      routines: routines,
    );
  }

  /// Every plan, newest day first, at most [limit].
  Future<List<LivePlan>> all({int limit = 60}) async {
    final rows =
        await (db.select(_plans)
              ..where((p) => p.deletedAt.isNull())
              ..orderBy([
                (p) => OrderingTerm.desc(p.startsAt),
                (p) => OrderingTerm.desc(p.createdAt),
              ])
              ..limit(limit))
            .get();
    return [for (final r in rows) await live(r)];
  }

  Future<PlanUndo?> rename(String id, String title) async {
    final row = await _row(id);
    final next = title.trim();
    if (row == null ||
        next.isEmpty ||
        next == row.title ||
        next == planName(row.title, row.startsAt)) {
      return null;
    }
    await _write(id, BuddyPlanTableCompanion(title: Value(next)));
    return () => _write(id, BuddyPlanTableCompanion(title: Value(row.title)));
  }

  /// How long before each step its heads-up comes; null turns them off.
  Future<void> setLead(String id, int? minutes) async {
    final row = await _row(id);
    if (row == null) return;
    final receipt = Map<String, dynamic>.from(jsonDecode(row.receipt) as Map);
    receipt['lead'] = minutes ?? -1;
    await _setReceipt(id, receipt);
  }

  /// Sets a Buddy plan's lifecycle status (`'active'`, `'paused'`, or
  /// `'stopped'`). Returns an Undo that restores the previous receipt.
  Future<PlanUndo?> setStatus(String id, String status) async {
    if (!const {'active', 'paused', 'stopped'}.contains(status)) {
      throw ArgumentError('Invalid plan status: $status');
    }
    final row = await _row(id);
    if (row == null) return null;
    final before = Map<String, dynamic>.from(jsonDecode(row.receipt) as Map);
    final current = switch (before['status']) {
      'paused' => 'paused',
      'stopped' => 'stopped',
      _ => 'active',
    };
    if (current == status) return null;
    final next = Map<String, dynamic>.from(before)..['status'] = status;
    if (status == 'paused') {
      next['pausedAt'] = clock().toIso8601String();
    } else if (status == 'active') {
      next.remove('pausedAt');
    }
    await _setReceipt(id, next);
    return () => _setReceipt(id, before);
  }

  Map<String, dynamic> _quieted(
    Map<String, dynamic> receipt,
    int taskId,
    bool remind,
  ) => {
    ...receipt,
    'quiet': [
      for (final v in (receipt['quiet'] as List? ?? const []))
        if (v != taskId) v,
      if (!remind) taskId,
    ],
  };

  /// Keeps the plan's own start and end in step with its steps.
  Future<void> _respan(String id) async {
    final p = await page(id);
    if (p == null) return;
    DateTime? first, last;
    void cover(DateTime from, DateTime to) {
      if (first == null || from.isBefore(first!)) first = from;
      if (last == null || to.isAfter(last!)) last = to;
    }

    for (final s in p.live.steps) {
      if (s.at != null) {
        cover(s.at!, s.at!.add(Duration(minutes: s.minutes ?? 30)));
      }
    }
    for (final r in p.reminders) {
      cover(r.scheduledAt, r.scheduledAt.add(const Duration(minutes: 30)));
    }
    if (first == null) return;
    await _write(
      id,
      BuddyPlanTableCompanion(startsAt: Value(first!), endsAt: Value(last!)),
    );
  }

  Future<void> _restoreRow(BuddyPlanRow row) => _write(
    row.id,
    BuddyPlanTableCompanion(
      title: Value(row.title),
      startsAt: Value(row.startsAt),
      endsAt: Value(row.endsAt),
      receipt: Value(row.receipt),
      deletedAt: const Value(null),
    ),
  );

  /// Changes an open step: what, when, how long, and whether it gets a
  /// heads-up. Its own reminders move with it. Null when it can't change
  /// (done, or its timer is running).
  Future<PlanUndo?> editStep(
    String id,
    int taskId, {
    required String title,
    required DateTime at,
    required int? minutes,
    required bool remind,
  }) => db.transaction(() async {
    final row = await _row(id);
    final task = await db.taskDao.getTaskById(taskId);
    if (row == null || task == null || task.actualCompletedDate != null) {
      return null;
    }
    Future<bool> put(String title, int? minutes) => db.taskDao.updateTask(
      TaskTableCompanion(
        id: Value(taskId),
        title: Value(title),
        estimatedMinutes: Value(minutes),
        updatedAt: Value(clock()),
      ),
    );
    if (!await put(title.trim(), minutes)) return null;
    final moved = task.plannedDate == at
        ? const <int, DateTime>{}
        : await db.taskDao.rescheduleMany({taskId: at});
    await _setReceipt(
      id,
      _quieted(
        Map<String, dynamic>.from(jsonDecode(row.receipt) as Map),
        taskId,
        remind,
      ),
    );
    await _respan(id);
    return () => db.transaction(() async {
      await put(task.title, task.estimatedMinutes);
      if (moved.isNotEmpty) await db.taskDao.rescheduleMany(moved);
      await _restoreRow(row);
    });
  });

  /// Adds a step to the plan: a real to-do in the day.
  Future<PlanUndo?> addStep(
    String id, {
    required String title,
    required DateTime at,
    int? minutes,
    bool remind = true,
  }) => db.transaction(() async {
    final row = await _row(id);
    if (row == null || title.trim().isEmpty) return null;
    final taskId = await db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: title.trim(),
        plannedDate: Value(at),
        estimatedMinutes: Value(minutes),
      ),
    );
    final receipt = Map<String, dynamic>.from(jsonDecode(row.receipt) as Map);
    receipt['tasks'] = [...?(receipt['tasks'] as List?), taskId];
    await _setReceipt(id, _quieted(receipt, taskId, remind));
    await _respan(id);
    return () => db.transaction(() async {
      await db.taskDao.deleteTask(taskId);
      await _restoreRow(row);
    });
  });

  /// Sets a step's micro steps. With [fit], the step's length becomes their
  /// total (when they have lengths). Ticking the last one does not finish
  /// the step: that stays the person's tap.
  Future<PlanUndo?> setMicroSteps(
    String id,
    int taskId,
    List<MicroStep> steps, {
    bool fit = false,
  }) => db.transaction(() async {
    final row = await _row(id);
    final task = await db.taskDao.getTaskById(taskId);
    if (row == null || task == null) return null;
    final notes = withMicroSteps(task.notes, steps);
    final total = fit ? microTotal(steps) : null;
    if (notes == (task.notes ?? '').trim() &&
        (total == null || total == task.estimatedMinutes)) {
      return null;
    }
    Future<bool> put(String? notes, int? minutes) => db.taskDao.updateTask(
      TaskTableCompanion(
        id: Value(taskId),
        notes: Value(notes == null || notes.isEmpty ? null : notes),
        estimatedMinutes: Value(minutes),
        updatedAt: Value(clock()),
      ),
    );
    if (!await put(notes, total ?? task.estimatedMinutes)) return null;
    if (total != null) await _respan(id);
    return () => db.transaction(() async {
      await put(task.notes, task.estimatedMinutes);
      await _restoreRow(row);
    });
  });

  /// Deletes a step's to-do, and so takes it out of the plan.
  Future<PlanUndo?> removeStep(String id, int taskId) async {
    final row = await _row(id);
    if (row == null || await db.taskDao.deleteTask(taskId) == 0) return null;
    await _respan(id);
    return () async {
      await db.taskDao.restoreDeletedTask(taskId);
      await _restoreRow(row);
    };
  }

  /// Moves everything still open to [day], keeping each time of day. Steps
  /// that had slipped to other days come back into the plan.
  Future<PlanUndo?> moveTo(String id, DateTime day) => db.transaction(() async {
    final p = await page(id);
    if (p == null) return null;
    final row = p.live.row;
    DateTime on(DateTime? at) =>
        DateTime(day.year, day.month, day.day, at?.hour ?? 0, at?.minute ?? 0);
    final open = [
      for (final s in [...p.live.steps, ...p.moved])
        if (!s.done && s.taskId != null) s,
    ];
    final moved = await db.taskDao.rescheduleMany({
      for (final s in open) s.taskId!: on(s.at),
    });
    final reminders = [
      for (final r in p.reminders)
        if (r.isActive) r,
    ];
    Future<void> setReminder(int id, DateTime at) =>
        (db.update(db.reminderTable)..where((r) => r.id.equals(id))).write(
          ReminderTableCompanion(
            scheduledAt: Value(at),
            alertSyncPending: const Value(true),
          ),
        );
    for (final r in reminders) {
      await setReminder(r.id, on(r.scheduledAt));
    }
    if (moved.isEmpty && reminders.isEmpty) return null;
    await unskipSteps(id, moved.keys.toSet());
    await _write(id, BuddyPlanTableCompanion(startsAt: Value(on(null))));
    await _respan(id);
    return () => db.transaction(() async {
      await db.taskDao.rescheduleMany(moved);
      for (final r in reminders) {
        await setReminder(r.id, r.scheduledAt);
      }
      await _restoreRow(row);
    });
  });

  /// "Move the rest": open steps go to tomorrow and leave this plan, so it
  /// stays an honest record of the day.
  Future<PlanUndo?> moveRest(String id, DateTime now) =>
      db.transaction(() async {
        final p = await page(id);
        final shift = p == null ? null : carryRest(p.live, now);
        if (shift == null) return null;
        final moved = await db.taskDao.rescheduleMany(shift.times);
        for (final t in moved.keys) {
          await skipStep(id, t);
        }
        return moved.isEmpty
            ? null
            : () => db.transaction(() async {
                await db.taskDao.rescheduleMany(moved);
                await _restoreRow(p!.live.row);
              });
      });

  /// Adds the same plan again on [day]; returns the new plan's id and Undo.
  /// Routines already repeat on their own, so they are left out.
  Future<(String, PlanUndo)?> again(String id, DateTime day) async {
    final p = await page(id);
    if (p == null) return null;
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${day.year}-${two(day.month)}-${two(day.day)}';
    String? time(DateTime? at) => at == null || (at.hour == 0 && at.minute == 0)
        ? null
        : formatHm(at.hour, at.minute);
    final writer = BuddyPlanWriter(db, clock: clock);
    final receipt = await writer.add({
      // As it was written, so the name follows the new day.
      'title': p.live.row.title,
      'items': [
        for (final s in [...p.live.steps, ...p.moved])
          {
            'kind': 'todo',
            'title': s.title,
            'date': date,
            'time': ?time(s.at),
            'minutes': ?s.minutes,
          },
        for (final r in p.reminders)
          {
            'kind': 'reminder',
            'title': r.title,
            'date': date,
            'time': ?time(r.scheduledAt),
          },
      ],
    });
    final made = receipt['plan'];
    if (made is! String) return null;
    if (p.live.receipt['lead'] case final int lead) {
      await setLead(made, lead < 0 ? null : lead);
    }
    return (made, () => writer.remove(receipt));
  }

  /// Takes the plan out of Your plans. With [andSteps] its open to-dos and
  /// reminders go too; finished ones always stay in your history.
  Future<PlanUndo?> delete(String id, {required bool andSteps}) async {
    final p = await page(id);
    if (p == null) return null;
    final gone = <int>[];
    final reminders = <Reminder>[];
    await db.transaction(() async {
      if (andSteps) {
        for (final s in [...p.live.steps, ...p.moved]) {
          if (s.done || s.taskId == null) continue;
          if (await db.taskDao.deleteTask(s.taskId!) > 0) gone.add(s.taskId!);
        }
        for (final r in p.reminders) {
          if (!r.isActive) continue;
          await db.reminderDao.deleteReminder(r.id);
          reminders.add(r);
        }
      }
      await remove(id);
    });
    return () async {
      for (final t in gone) {
        await db.taskDao.restoreDeletedTask(t);
      }
      for (final r in reminders) {
        await db.reminderDao.restoreDeletedReminder(r, const []);
      }
      await _restoreRow(p.live.row);
    };
  }
}

/// Re-reads with [read] now and whenever a plan, to-do or reminder changes.
Stream<T> _fresh<T>(AppDatabase db, Future<T> Function() read) async* {
  yield await read();
  await for (final _ in db.tableUpdates(
    TableUpdateQuery.onAllTables([
      db.buddyPlanTable,
      db.taskTable,
      db.reminderTable,
    ]),
  )) {
    yield await read();
  }
}

/// Your plans, newest day first, up to the given number.
final planListProvider = StreamProvider.autoDispose.family<List<LivePlan>, int>(
  (ref, limit) {
    final store = ref.watch(buddyPlansProvider);
    return _fresh(ref.watch(databaseProvider), () => store.all(limit: limit));
  },
);

/// One plan, whole; null when it has been deleted.
final planPageProvider = StreamProvider.autoDispose.family<PlanPage?, String>((
  ref,
  id,
) {
  final store = ref.watch(buddyPlansProvider);
  return _fresh(ref.watch(databaseProvider), () => store.page(id));
});
