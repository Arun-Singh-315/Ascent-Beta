import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:flutter/foundation.dart' show mapEquals;

import '../database/app_database.dart';
import 'buddy_plans.dart';
import 'plan_book.dart';
import 'plan_recipe.dart';

export 'plan_recipe.dart';

/// How one past day of a plan went.
typedef DayTally = ({int done, int total, List<String> missed});

/// What a plan made of many days keeps in its receipt: the recipe lives in
/// the plan, today's to-dos in `tasks` (with `idx`: to-do id → recipe
/// step), and each past day as a one-line tally in `days`. Nothing is
/// copied ahead of time.
extension PlanReceipt on LivePlan {
  PlanRecipe? get recipe => PlanRecipe.fromJson(plan['recipe']);

  /// The day today's steps belong to ("yyyy-MM-dd").
  String? get liveDay => receipt['day'] as String?;

  Map<int, int> get stepIndex => {
    for (final e in ((receipt['idx'] as Map?) ?? const {}).entries)
      int.parse('${e.key}'): (e.value as num).toInt(),
  };

  /// Past days, oldest first.
  List<(DateTime, DayTally)> get history {
    final raw = (receipt['days'] as Map?) ?? const {};
    final out = <(DateTime, DayTally)>[];
    for (final e in raw.entries) {
      final d = DateTime.tryParse('${e.key}');
      final v = e.value;
      if (d == null || v is! Map) continue;
      out.add((
        d,
        (
          done: (v['done'] as num?)?.toInt() ?? 0,
          total: (v['total'] as num?)?.toInt() ?? 0,
          missed: [for (final m in (v['missed'] as List? ?? const [])) '$m'],
        ),
      ));
    }
    return out..sort((a, b) => a.$1.compareTo(b.$1));
  }

  /// Whether to-do [taskId] is a "nice to have" today.
  bool isNice(int taskId) {
    final r = recipe;
    final i = stepIndex[taskId];
    if (r != null && i != null && i < r.steps.length) return r.steps[i].nice;
    return (receipt['nice'] as List? ?? const []).contains(taskId);
  }

  /// Whether to-do [taskId] keeps its clock time when things move.
  bool isFixed(int taskId) {
    final r = recipe;
    final i = stepIndex[taskId];
    if (r != null && i != null && i < r.steps.length) {
      return r.steps[i].isFixed;
    }
    return (receipt['fixed'] as List? ?? const []).contains(taskId);
  }
}

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);
bool _timed(DateTime? t) => t != null && (t.hour != 0 || t.minute != 0);

/// A plan that lives on many days, and the knobs that change a day in one
/// tap. Every change returns its Undo, or null when nothing changed.
extension PlanDays on BuddyPlans {
  Future<BuddyPlanRow?> _get(String id) => (db.select(
    db.buddyPlanTable,
  )..where((p) => p.id.equals(id) & p.deletedAt.isNull())).getSingleOrNull();

  Future<void> _put(
    String id, {
    Map<String, dynamic>? plan,
    Map<String, dynamic>? receipt,
    DateTime? startsAt,
    DateTime? endsAt,
  }) => (db.update(db.buddyPlanTable)..where((p) => p.id.equals(id))).write(
    BuddyPlanTableCompanion(
      plan: plan == null ? const Value.absent() : Value(jsonEncode(plan)),
      receipt: receipt == null
          ? const Value.absent()
          : Value(jsonEncode(receipt)),
      startsAt: startsAt == null ? const Value.absent() : Value(startsAt),
      endsAt: endsAt == null ? const Value.absent() : Value(endsAt),
      updatedAt: Value(clock()),
    ),
  );

  Future<PlanUndo> _snapshot(BuddyPlanRow row) async =>
      () => (db.update(db.buddyPlanTable)..where((p) => p.id.equals(row.id)))
          .write(
            BuddyPlanTableCompanion(
              plan: Value(row.plan),
              receipt: Value(row.receipt),
              startsAt: Value(row.startsAt),
              endsAt: Value(row.endsAt),
              deletedAt: const Value(null),
            ),
          );

  Future<LivePlan?> _live(String id) async {
    final row = await _get(id);
    return row == null ? null : live(row);
  }

  /// Makes plan [id] run for [days] days from its day ([weekdays] only,
  /// when given). Today's steps become the recipe: a step that starts
  /// within 15 min of the one before flows after it; one after a longer gap
  /// keeps its clock time. Changing [days] later is one field.
  Future<PlanUndo?> setDays(
    String id,
    int days, {
    Set<int>? weekdays,
  }) => db.transaction(() async {
    final row = await _get(id);
    final p = row == null ? null : await live(row);
    if (row == null || p == null) return null;
    final undo = await _snapshot(row);
    final plan = p.plan;
    final receipt = p.receipt;
    final have = p.recipe;
    if (have != null) {
      final next = have.copyWith(
        days: days.clamp(1, 3660),
        weekdays: weekdays ?? have.weekdays,
      );
      if (next == have) return null;
      await _put(id, plan: {...plan, 'recipe': next.toJson()});
      return undo;
    }
    if (days <= 1 && (weekdays == null || weekdays.isEmpty)) return null;
    final timed = [
      for (final s in p.steps)
        if (s.at != null && s.taskId != null) s,
    ];
    final anyTime = [
      for (final s in p.steps)
        if (s.at == null && s.taskId != null) s,
    ];
    if (timed.isEmpty && anyTime.isEmpty) return null;
    final tasks = {
      for (final t in await (db.select(
        db.taskTable,
      )..where((t) => t.id.isIn([for (final s in p.steps) ?s.taskId]))).get())
        t.id: t,
    };
    final steps = <RecipeStep>[];
    final idx = <String, int>{};
    DateTime? end;
    for (final s in timed) {
      final gap = end == null ? 0 : s.at!.difference(end).inMinutes;
      final fixed = end != null && gap > 15;
      final hm =
          '${s.at!.hour.toString().padLeft(2, '0')}:${s.at!.minute.toString().padLeft(2, '0')}';
      idx['${s.taskId}'] = steps.length;
      steps.add(
        RecipeStep(
          s.title,
          minutes: s.minutes,
          fixed: fixed ? hm : null,
          notes: tasks[s.taskId]?.notes,
          nice: (receipt['nice'] as List? ?? const []).contains(s.taskId),
        ),
      );
      end = s.at!.add(
        Duration(minutes: (s.minutes ?? 0) > 0 ? s.minutes! : 30),
      );
    }
    final first = timed.isEmpty ? null : timed.first.at!;
    final recipe = PlanRecipe(
      steps: steps,
      from: _d(row.startsAt),
      days: days.clamp(1, 3660),
      weekdays: weekdays ?? const {},
      start: first == null
          ? '09:00'
          : '${first.hour.toString().padLeft(2, '0')}:${first.minute.toString().padLeft(2, '0')}',
    );
    await _put(
      id,
      plan: {...plan, 'recipe': recipe.toJson()},
      receipt: {...receipt, 'idx': idx, 'day': ymdOf(_d(row.startsAt))},
    );
    return undo;
  });

  /// Brings every many-day plan to [now]'s day: the day before is kept as
  /// a tally (its open steps leave Things, they were that day's), and
  /// today's steps are made from the recipe, laid out from its start.
  /// Cheap when there's nothing to do; safe to call often (app start,
  /// resume, midnight).
  Future<void> rollOver(DateTime now) async {
    final today = _d(now);
    final rows = await (db.select(
      db.buddyPlanTable,
    )..where((p) => p.deletedAt.isNull())).get();
    for (final row in rows) {
      if (!row.plan.contains('"recipe"')) continue;
      await db.transaction(() async {
        final fresh = await _get(row.id);
        if (fresh == null) return;
        final p = await live(fresh);
        final recipe = p.recipe;
        if (recipe == null || p.liveDay == ymdOf(today)) return;
        final receipt = p.receipt;
        final days = Map<String, dynamic>.from(
          (receipt['days'] as Map?) ?? const {},
        );
        // Yesterday (or whenever it last ran) becomes a tally.
        if (p.liveDay case final String day when p.total > 0) {
          days[day] = {
            'done': p.done,
            'total': p.total,
            'missed': [
              for (final s in p.steps)
                if (!s.done) s.title,
            ],
          };
          for (final s in p.steps) {
            if (!s.done && s.taskId != null) {
              await db.taskDao.deleteTask(s.taskId!, bypassProtection: true);
            }
          }
        }
        final next = recipe.nextDay(today);
        final tasks = <int>[];
        final idx = <String, int>{};
        var starts = fresh.startsAt, ends = fresh.endsAt;
        if (next != null && next == today) {
          final placed = layDay(recipe, today);
          for (final s in placed) {
            final step = recipe.steps[s.index];
            final id = await db.taskDao.insertTask(
              TaskTableCompanion.insert(
                title: step.title,
                plannedDate: Value(s.at),
                estimatedMinutes: Value(step.minutes),
                notes: Value(
                  step.notes == null
                      ? null
                      : withMicroSteps(step.notes, [
                          for (final m in microSteps(step.notes))
                            m.copyWith(done: false),
                        ]),
                ),
              ),
            );
            tasks.add(id);
            idx['$id'] = s.index;
          }
          if (placed.isNotEmpty) {
            starts = placed.first.at;
            ends = placed
                .map((s) => s.end)
                .reduce((a, b) => a.isAfter(b) ? a : b);
          }
        } else if (next != null) {
          // Not today: it shows as coming up on its next day.
          final placed = layDay(recipe, next);
          if (placed.isNotEmpty) {
            starts = placed.first.at;
            ends = placed.last.end;
          }
        }
        await _put(
          fresh.id,
          receipt: {
            ...receipt,
            'tasks': tasks,
            'idx': idx,
            'day': next == today ? ymdOf(today) : null,
            'days': days,
            'skipped': const [],
          },
          startsAt: starts,
          endsAt: ends,
        );
      });
    }
  }

  List<TodayStep> _today(LivePlan p) => [
    for (final s in p.steps)
      if (s.taskId != null)
        (
          id: s.taskId!,
          at: _timed(s.at) ? s.at : null,
          minutes: (s.minutes ?? 0) > 0 ? s.minutes! : 30,
          fixed: p.isFixed(s.taskId!),
          done: s.done,
        ),
  ];

  Future<PlanUndo?> _move(String id, Map<int, DateTime> times) async {
    if (times.isEmpty) return null;
    final row = await _get(id);
    if (row == null) return null;
    final undo = await _snapshot(row);
    final old = await db.taskDao.rescheduleMany(times);
    await _respanAll(id);
    return () async {
      await db.taskDao.rescheduleMany(old);
      await undo();
    };
  }

  Future<void> _respanAll(String id) async {
    final p = await _live(id);
    if (p == null) return;
    DateTime? first, last;
    for (final s in p.steps) {
      if (!_timed(s.at)) continue;
      final e = s.at!.add(
        Duration(minutes: (s.minutes ?? 0) > 0 ? s.minutes! : 30),
      );
      if (first == null || s.at!.isBefore(first)) first = s.at;
      if (last == null || e.isAfter(last)) last = e;
    }
    if (first != null) await _put(id, startsAt: first, endsAt: last);
  }

  /// "I'm up" / "Start now": today's open flowing steps run one after
  /// another from [anchor]; fixed ones stay.
  Future<PlanUndo?> flowFrom(String id, DateTime anchor) async {
    final p = await _live(id);
    if (p == null) return null;
    return _move(
      id,
      reflow(_today(p), anchor, gap: p.recipe?.breakMinutes ?? 0),
    );
  }

  /// "I'm up" for the whole day: every plan of today whose next open step
  /// is within two hours (or already late) starts from [now]. Returns one
  /// Undo for all, or null when nothing moved.
  Future<PlanUndo?> imUp(DateTime now) async {
    final today = _d(now);
    final rows = await between(today, today.add(const Duration(days: 1)));
    final undos = <PlanUndo>[];
    for (final row in rows) {
      final p = await live(row);
      final open = [
        for (final s in _today(p))
          if (!s.done && !s.fixed && s.at != null && _d(s.at!) == today) s,
      ]..sort((a, b) => a.at!.compareTo(b.at!));
      if (open.isEmpty ||
          open.first.at!.isAfter(now.add(const Duration(hours: 2)))) {
        continue;
      }
      final u = await flowFrom(row.id, now);
      if (u != null) undos.add(u);
    }
    if (undos.isEmpty) return null;
    return () async {
      for (final u in undos.reversed) {
        await u();
      }
    };
  }

  /// ◀ ▶: every open flowing step of today [minutes] later (or earlier).
  Future<PlanUndo?> shift(String id, int minutes) async {
    final p = await _live(id);
    if (p == null) return null;
    return _move(id, shiftOpen(_today(p), minutes));
  }

  /// Breaks ±: the pause between flowing steps grows or shrinks by
  /// [delta] (0–60 min); today's open steps move to fit. Sticks for the
  /// days after.
  Future<PlanUndo?> breaks(String id, int delta, DateTime now) async {
    final row = await _get(id);
    final p = row == null ? null : await live(row);
    if (row == null || p == null) return null;
    final undo = await _snapshot(row);
    final recipe = p.recipe;
    final current = recipe?.breakMinutes ?? (p.receipt['break'] as int? ?? 0);
    final gap = (current + delta).clamp(0, 60);
    if (gap == current) return null;
    if (recipe != null) {
      await _put(
        id,
        plan: {
          ...p.plan,
          'recipe': recipe.copyWith(breakMinutes: gap).toJson(),
        },
      );
    } else {
      await _put(id, receipt: {...p.receipt, 'break': gap});
    }
    final today = _today(p);
    final open = [
      for (final s in today)
        if (!s.done && !s.fixed && s.at != null) s,
    ]..sort((a, b) => a.at!.compareTo(b.at!));
    var moved = const <int, DateTime>{};
    if (open.isNotEmpty) {
      final from = open.first.at!;
      moved = await db.taskDao.rescheduleMany(reflow(today, from, gap: gap));
      await _respanAll(id);
    }
    return () async {
      if (moved.isNotEmpty) await db.taskDao.rescheduleMany(moved);
      await undo();
    };
  }

  /// Stretch / Squeeze: every open step's length by [delta] minutes (never
  /// under 5); the rest moves to fit. Sticks for the days after.
  Future<PlanUndo?> stretch(String id, int delta, DateTime now) async {
    final row = await _get(id);
    final p = row == null ? null : await live(row);
    if (row == null || p == null) return null;
    final undo = await _snapshot(row);
    final old = <int, int?>{};
    for (final s in p.steps) {
      if (s.done || s.taskId == null) continue;
      final len = (s.minutes ?? 0) > 0 ? s.minutes! : 30;
      final next = (len + delta).clamp(5, 600);
      if (next == len) continue;
      old[s.taskId!] = s.minutes;
      await db.taskDao.updateTask(
        TaskTableCompanion(
          id: Value(s.taskId!),
          estimatedMinutes: Value(next),
          updatedAt: Value(clock()),
        ),
      );
    }
    if (old.isEmpty) return null;
    final recipe = p.recipe;
    if (recipe != null) {
      final idx = p.stepIndex;
      final steps = [...recipe.steps];
      for (final e in old.keys) {
        final i = idx[e];
        if (i == null || i >= steps.length) continue;
        steps[i] = steps[i].copyWith(
          minutes: (steps[i].length + delta).clamp(5, 600),
        );
      }
      await _put(
        id,
        plan: {
          ...p.plan,
          'recipe': recipe.copyWith(steps: steps).toJson(),
        },
      );
    }
    final after = await _live(id);
    final today = after == null ? const <TodayStep>[] : _today(after);
    final open = [
      for (final s in today)
        if (!s.done && !s.fixed && s.at != null) s,
    ]..sort((a, b) => a.at!.compareTo(b.at!));
    var moved = const <int, DateTime>{};
    if (open.isNotEmpty) {
      final from = open.first.at!;
      moved = await db.taskDao.rescheduleMany(
        reflow(today, from, gap: recipe?.breakMinutes ?? 0),
      );
    }
    await _respanAll(id);
    return () async {
      for (final e in old.entries) {
        await db.taskDao.updateTask(
          TaskTableCompanion(
            id: Value(e.key),
            estimatedMinutes: Value(e.value),
          ),
        );
      }
      if (moved.isNotEmpty) await db.taskDao.rescheduleMany(moved);
      await undo();
    };
  }

  /// Marks a step "nice to have" (or "must"), here and on the days after.
  Future<PlanUndo?> setNice(String id, int taskId, bool nice) async {
    final row = await _get(id);
    final p = row == null ? null : await live(row);
    if (row == null || p == null || p.isNice(taskId) == nice) return null;
    final undo = await _snapshot(row);
    final recipe = p.recipe;
    final i = p.stepIndex[taskId];
    if (recipe != null && i != null && i < recipe.steps.length) {
      final steps = [...recipe.steps];
      steps[i] = steps[i].copyWith(nice: nice);
      await _put(
        id,
        plan: {
          ...p.plan,
          'recipe': recipe.copyWith(steps: steps).toJson(),
        },
      );
    } else {
      final list = {
        for (final x in (p.receipt['nice'] as List? ?? const [])) x as int,
      };
      nice ? list.add(taskId) : list.remove(taskId);
      await _put(id, receipt: {...p.receipt, 'nice': list.toList()});
    }
    return undo;
  }

  /// Pins a step to its clock time (or lets it flow again).
  Future<PlanUndo?> setFixed(String id, int taskId, bool fixed) async {
    final row = await _get(id);
    final p = row == null ? null : await live(row);
    if (row == null || p == null || p.isFixed(taskId) == fixed) return null;
    final undo = await _snapshot(row);
    final recipe = p.recipe;
    final i = p.stepIndex[taskId];
    final step = p.steps.where((s) => s.taskId == taskId).firstOrNull;
    if (recipe != null && i != null && i < recipe.steps.length) {
      final steps = [...recipe.steps];
      final at = step?.at;
      steps[i] = fixed && at != null
          ? steps[i].copyWith(
              fixed:
                  '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
            )
          : steps[i].copyWith(clearFixed: true);
      await _put(
        id,
        plan: {
          ...p.plan,
          'recipe': recipe.copyWith(steps: steps).toJson(),
        },
      );
    } else {
      final list = {
        for (final x in (p.receipt['fixed'] as List? ?? const [])) x as int,
      };
      fixed ? list.add(taskId) : list.remove(taskId);
      await _put(id, receipt: {...p.receipt, 'fixed': list.toList()});
    }
    return undo;
  }

  /// Drop the "nice to haves" for today: they leave today (a many-day
  /// plan brings them back tomorrow; a one-day plan moves them there).
  /// The rest close up from [now].
  Future<PlanUndo?> dropNice(String id, DateTime now) async {
    final row = await _get(id);
    final p = row == null ? null : await live(row);
    if (row == null || p == null) return null;
    final nice = [
      for (final s in p.steps)
        if (!s.done && s.taskId != null && p.isNice(s.taskId!)) s,
    ];
    if (nice.isEmpty) return null;
    final undo = await _snapshot(row);
    final many = p.recipe != null;
    final deleted = <int>[];
    var moved = const <int, DateTime>{};
    if (many) {
      for (final s in nice) {
        if (await db.taskDao.deleteTask(s.taskId!, bypassProtection: true) >
            0) {
          deleted.add(s.taskId!);
        }
      }
    } else {
      moved = await db.taskDao.rescheduleMany({
        for (final s in nice)
          s.taskId!: (s.at ?? _d(now).add(const Duration(hours: 9))).add(
            const Duration(days: 1),
          ),
      });
      await _put(
        id,
        receipt: {
          ...p.receipt,
          'skipped': [
            ...(p.receipt['skipped'] as List? ?? const []),
            for (final s in nice) s.taskId,
          ],
        },
      );
    }
    final after = await _live(id);
    var closed = const <int, DateTime>{};
    if (after != null) {
      final today = _today(after);
      final open = [
        for (final s in today)
          if (!s.done && !s.fixed && s.at != null) s,
      ]..sort((a, b) => a.at!.compareTo(b.at!));
      if (open.isNotEmpty) {
        final from = open.first.at!;
        closed = await db.taskDao.rescheduleMany(
          reflow(today, from, gap: p.recipe?.breakMinutes ?? 0),
        );
      }
    }
    await _respanAll(id);
    return () async {
      if (closed.isNotEmpty) await db.taskDao.rescheduleMany(closed);
      for (final t in deleted) {
        await db.taskDao.restoreDeletedTask(t);
      }
      if (moved.isNotEmpty) await db.taskDao.rescheduleMany(moved);
      await undo();
    };
  }

  /// Not today: a many-day plan skips today (today's open steps leave,
  /// the streak forgives it); a one-day plan moves to tomorrow.
  Future<PlanUndo?> notToday(String id, DateTime now) async {
    final row = await _get(id);
    final p = row == null ? null : await live(row);
    if (row == null || p == null) return null;
    final recipe = p.recipe;
    if (recipe == null) {
      return moveTo(id, _d(now).add(const Duration(days: 1)));
    }
    final undo = await _snapshot(row);
    final deleted = <int>[];
    for (final s in p.steps) {
      if (s.done || s.taskId == null) continue;
      if (await db.taskDao.deleteTask(s.taskId!, bypassProtection: true) > 0) {
        deleted.add(s.taskId!);
      }
    }
    final next = recipe.skipping(_d(now));
    final after = next.nextDay(_d(now));
    final placed = after == null ? const <PlacedStep>[] : layDay(next, after);
    await _put(
      id,
      plan: {...p.plan, 'recipe': next.toJson()},
      startsAt: placed.isEmpty ? null : placed.first.at,
      endsAt: placed.isEmpty ? null : placed.last.end,
    );
    return () async {
      for (final t in deleted) {
        await db.taskDao.restoreDeletedTask(t);
      }
      await undo();
    };
  }

  /// After you change today's steps by hand (rename, length, parts, add,
  /// remove), a many-day plan takes today's shape for the days after:
  /// steps keep whether they are fixed or nice, a fixed one keeps its new
  /// time, and new steps flow. A one-day plan is left as it is.
  Future<void> adoptToday(String id) async {
    final row = await _get(id);
    final p = row == null ? null : await live(row);
    final recipe = p?.recipe;
    if (row == null || p == null || recipe == null) return;
    final idx = p.stepIndex;
    final tasks = {
      for (final t in await (db.select(
        db.taskTable,
      )..where((t) => t.id.isIn([for (final s in p.steps) ?s.taskId]))).get())
        t.id: t,
    };
    final steps = <RecipeStep>[];
    final nextIdx = <String, int>{};
    for (final s in p.steps) {
      if (s.taskId == null) continue;
      final i = idx[s.taskId];
      final was = i != null && i < recipe.steps.length ? recipe.steps[i] : null;
      final at = s.at;
      final hm = at == null
          ? null
          : '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
      nextIdx['${s.taskId}'] = steps.length;
      steps.add(
        RecipeStep(
          s.title,
          minutes: s.minutes,
          fixed: (was?.isFixed ?? false) ? hm : null,
          nice: was?.nice ?? false,
          notes: tasks[s.taskId]?.notes,
        ),
      );
    }
    final next = recipe.copyWith(steps: steps);
    if (next == recipe &&
        mapEquals(nextIdx, {
          for (final e in idx.entries) '${e.key}': e.value,
        })) {
      return;
    }
    await _put(
      id,
      plan: {...p.plan, 'recipe': next.toJson()},
      receipt: {...p.receipt, 'idx': nextIdx},
    );
  }
}

/// Two plans that want the same time today.
typedef PlanClash = ({LivePlan first, PlanStep a, LivePlan second, PlanStep b});

/// Open steps of different plans that overlap on [now]'s day, earliest
/// first (one per pair of plans).
List<PlanClash> planClashes(List<LivePlan> plans, DateTime now) {
  final today = _d(now);
  final steps = [
    for (final p in plans)
      if (p.isActive)
        for (final s in p.steps)
          if (!s.done && _timed(s.at) && _d(s.at!) == today) (p, s),
  ]..sort((x, y) => x.$2.at!.compareTo(y.$2.at!));
  final out = <PlanClash>[];
  final seen = <String>{};
  for (var i = 0; i < steps.length; i++) {
    final (pa, a) = steps[i];
    final aEnd = a.at!.add(
      Duration(minutes: (a.minutes ?? 0) > 0 ? a.minutes! : 30),
    );
    for (var j = i + 1; j < steps.length; j++) {
      final (pb, b) = steps[j];
      if (!b.at!.isBefore(aEnd)) break;
      if (pa.id == pb.id) continue;
      final key = ([pa.id, pb.id]..sort()).join();
      if (!seen.add(key)) continue;
      out.add((first: pa, a: a, second: pb, b: b));
    }
  }
  return out;
}
