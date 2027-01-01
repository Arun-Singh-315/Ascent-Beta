import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import 'package:intl/intl.dart';

import '../utils/uuid.dart';
import 'buddy_plan.dart';
import 'buddy_pulse.dart';
import 'micro_steps.dart';

export 'micro_steps.dart';

/// One step of an added plan as it stands now.
class PlanStep {
  const PlanStep({
    required this.title,
    this.at,
    this.minutes,
    this.taskId,
    this.done = false,
    this.micro = const [],
  });
  final String title;

  /// Its micro steps ("warm-up · 5 min"), from the to-do's notes.
  final List<MicroStep> micro;
  final DateTime? at;
  final int? minutes;
  final int? taskId;
  final bool done;
}

/// A plan's name with "today", "tomorrow" and "tonight" as the weekday they
/// meant, so a plan made yesterday never says "Tomorrow" today. It follows
/// the plan when its day moves.
String planName(String title, DateTime day) {
  final weekday = DateFormat('EEEE').format(day);
  return title.replaceAllMapped(
    RegExp(r'\b(today|tomorrow|tonight)\b', caseSensitive: false),
    (m) => m[0]!.toLowerCase() == 'tonight' ? '$weekday night' : weekday,
  );
}

/// A plan made with Buddy that is in the day, with how far along it is.
class LivePlan {
  const LivePlan({required this.row, required this.steps});
  final BuddyPlanRow row;
  final List<PlanStep> steps;

  String get id => row.id;
  String get title => planName(row.title, row.startsAt);
  int get done => steps.where((s) => s.done).length;
  int get total => steps.length;
  bool get finished => total > 0 && done == total;

  /// When the last timed step ends now (steps move when snoozed or
  /// skipped), else when the plan was made to end.
  DateTime get endsAt {
    var end = row.endsAt;
    var any = false;
    for (final s in steps) {
      if (s.at == null) continue;
      final e = s.at!.add(Duration(minutes: s.minutes ?? 30));
      if (!any || e.isAfter(end)) end = e;
      any = true;
    }
    return end;
  }

  /// Open steps whose time is over (their length, at least [slipGrace]).
  List<PlanStep> missed(DateTime now) => [
    for (final s in steps)
      if (!s.done && s.at != null && now.isAfter(_over(s))) s,
  ];

  static DateTime _over(PlanStep s) {
    final length = Duration(minutes: s.minutes ?? 0);
    return s.at!.add(length > slipGrace ? length : slipGrace);
  }

  /// The step to do now or the one coming up: never one already missed.
  /// Timed steps come first, then any without a time.
  PlanStep? upNext(DateTime now) {
    PlanStep? timed, anyTime;
    for (final s in steps) {
      if (s.done) continue;
      if (s.at == null) {
        anyTime ??= s;
      } else if (!now.isAfter(_over(s)) &&
          (timed == null || s.at!.isBefore(timed.at!))) {
        timed = s;
      }
    }
    return timed ?? anyTime;
  }

  /// How long before each step its heads-up comes (10 min unless changed on
  /// the plan's page); null when they're off.
  Duration? get lead => switch (receipt['lead']) {
    final int m when m < 0 => null,
    final int m => Duration(minutes: m),
    _ => const Duration(minutes: 10),
  };

  /// Steps that get no heads-up.
  Set<int> get quiet => {
    for (final id in (receipt['quiet'] as List? ?? const [])) id as int,
  };

  /// Plan lifecycle stored inside [receipt]: `'active'`, `'paused'`, or
  /// `'stopped'`. Zero schema migration required.
  String get status => switch (receipt['status']) {
    'paused' => 'paused',
    'stopped' => 'stopped',
    _ => 'active',
  };

  bool get isActive => status == 'active';
  bool get isPaused => status == 'paused';
  bool get isStopped => status == 'stopped';

  DateTime? get pausedAt => DateTime.tryParse('${receipt['pausedAt'] ?? ''}');

  Map<String, dynamic> get plan =>
      Map<String, dynamic>.from(jsonDecode(row.plan) as Map);
  Map<String, dynamic> get receipt =>
      Map<String, dynamic>.from(jsonDecode(row.receipt) as Map);
}

/// The one write path for added plans (CLAUDE.md, §7).
class BuddyPlans {
  BuddyPlans(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() clock;

  $BuddyPlanTableTable get _t => db.buddyPlanTable;

  /// When [plan]'s timed items start and end (or its day, when none are
  /// timed).
  static (DateTime, DateTime)? span(Map<String, dynamic> plan) {
    DateTime? first, last;
    for (final i in planItems(plan)) {
      final day = DateTime.tryParse(i['date'] as String? ?? '');
      if (day == null) continue;
      final hm = parseHm(i['time'] as String?);
      final at = hm == null
          ? DateTime(day.year, day.month, day.day)
          : DateTime(day.year, day.month, day.day, hm.$1, hm.$2);
      final end = hm == null
          ? at.add(const Duration(days: 1))
          : at.add(Duration(minutes: (i['minutes'] as num?)?.toInt() ?? 30));
      if (first == null || at.isBefore(first)) first = at;
      if (last == null || end.isAfter(last)) last = end;
    }
    return first == null ? null : (first, last!);
  }

  /// Saves an added plan; returns its id, or null when it has no dated item.
  Future<String?> save(
    Map<String, dynamic> plan,
    Map<String, dynamic> receipt,
  ) async {
    final when = span(plan);
    if (when == null) return null;
    final now = clock();
    final id = newUuid();
    await db
        .into(_t)
        .insert(
          BuddyPlanRow(
            id: id,
            title: (plan['title'] as String?)?.trim().isNotEmpty == true
                ? (plan['title'] as String).trim()
                : 'Your plan',
            startsAt: when.$1,
            endsAt: when.$2,
            plan: jsonEncode(plan),
            receipt: jsonEncode(receipt),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  /// Takes a plan out (Undo of adding it). Soft delete, so sync sees it.
  Future<void> remove(String id) async {
    final now = clock();
    await (db.update(_t)..where((p) => p.id.equals(id))).write(
      BuddyPlanTableCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }

  /// Plans touching [from]..[to], earliest first.
  Stream<List<BuddyPlanRow>> watchBetween(DateTime from, DateTime to) =>
      (db.select(_t)
            ..where(
              (p) =>
                  p.deletedAt.isNull() &
                  p.endsAt.isBiggerThanValue(from) &
                  p.startsAt.isSmallerThanValue(to),
            )
            ..orderBy([(p) => OrderingTerm.asc(p.startsAt)]))
          .watch();

  Future<List<BuddyPlanRow>> between(DateTime from, DateTime to) =>
      watchBetween(from, to).first;

  /// [row] with its steps read from the to-dos it made. Steps whose to-do
  /// was deleted drop out; routines count as steps that are never "done"
  /// here (they live in their own plan).
  Future<LivePlan> live(BuddyPlanRow row) async {
    final receipt = jsonDecode(row.receipt) as Map;
    // Skipped steps went to another day: they leave this plan.
    final skipped = {
      for (final id in (receipt['skipped'] as List? ?? const [])) id as int,
    };
    final ids = [
      for (final id in (receipt['tasks'] as List? ?? const []))
        if (!skipped.contains(id)) id as int,
    ];
    final tasks = ids.isEmpty
        ? const <Task>[]
        : await (db.select(db.taskTable)..where((t) => t.id.isIn(ids))).get();
    final steps =
        [
          for (final t in tasks)
            PlanStep(
              title: t.title,
              at:
                  t.plannedDate != null &&
                      (t.plannedDate!.hour != 0 || t.plannedDate!.minute != 0)
                  ? t.plannedDate
                  : null,
              minutes: t.estimatedMinutes,
              taskId: t.id,
              done: t.actualCompletedDate != null,
              micro: microSteps(t.notes),
            ),
        ]..sort((a, b) {
          if (a.at == null) return b.at == null ? 0 : 1;
          if (b.at == null) return -1;
          return a.at!.compareTo(b.at!);
        });
    return LivePlan(row: row, steps: steps);
  }
}

extension PlanMoves on BuddyPlans {
  /// Moves to-dos to new start times (a plan heads-up's +15 min or Skip).
  Future<void> moveSteps(Map<int, DateTime> times) => db.transaction(() async {
    final now = clock();
    for (final e in times.entries) {
      await (db.update(db.taskTable)..where((t) => t.id.equals(e.key))).write(
        TaskTableCompanion(plannedDate: Value(e.value), updatedAt: Value(now)),
      );
    }
  });

  /// Marks [taskId] skipped in plan [id], so it leaves the plan's count.
  Future<void> skipStep(String id, int taskId) async {
    final row = await (db.select(
      db.buddyPlanTable,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (row == null) return;
    final receipt = Map<String, dynamic>.from(jsonDecode(row.receipt) as Map);
    receipt['skipped'] = {...?(receipt['skipped'] as List?), taskId}.toList();
    await (db.update(db.buddyPlanTable)..where((p) => p.id.equals(id))).write(
      BuddyPlanTableCompanion(
        receipt: Value(jsonEncode(receipt)),
        updatedAt: Value(clock()),
      ),
    );
  }

  /// Takes the skip off [ids] in plan [id] (a rest day that was undone).
  Future<void> unskipSteps(String id, Set<int> ids) async {
    final row = await (db.select(
      db.buddyPlanTable,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (row == null || ids.isEmpty) return;
    final receipt = Map<String, dynamic>.from(jsonDecode(row.receipt) as Map);
    receipt['skipped'] = [
      for (final s in (receipt['skipped'] as List? ?? const []))
        if (!ids.contains(s)) s,
    ];
    await (db.update(db.buddyPlanTable)..where((p) => p.id.equals(id))).write(
      BuddyPlanTableCompanion(
        receipt: Value(jsonEncode(receipt)),
        updatedAt: Value(clock()),
      ),
    );
  }

  /// The lengths they settled on in recent plans (lowercase title →
  /// minutes; the latest plan wins). Learned from what they actually added,
  /// so their changes on the card count.
  Future<Map<String, int>> usualLengths({int plans = 20}) async {
    final rows =
        await (db.select(db.buddyPlanTable)
              ..where((p) => p.deletedAt.isNull())
              ..orderBy([(p) => OrderingTerm.desc(p.createdAt)])
              ..limit(plans))
            .get();
    final out = <String, int>{};
    for (final r in rows) {
      final plan = Map<String, dynamic>.from(jsonDecode(r.plan) as Map);
      for (final i in planItems(plan)) {
        final title = (i['title'] as String? ?? '').trim().toLowerCase();
        final m = (i['minutes'] as num?)?.toInt();
        if (title.isEmpty || m == null || m <= 0) continue;
        out.putIfAbsent(title, () => m);
      }
    }
    return out;
  }

  /// How their last few finished plans went, one line each, for Buddy to
  /// learn from ("Your evening (Tue 9 Dec): 2 of 3 done; skipped Gym").
  Future<List<String>> lessons({int plans = 3}) async {
    final now = clock();
    final rows =
        await (db.select(db.buddyPlanTable)
              ..where(
                (p) => p.deletedAt.isNull() & p.endsAt.isSmallerThanValue(now),
              )
              ..orderBy([(p) => OrderingTerm.desc(p.endsAt)])
              ..limit(plans))
            .get();
    final out = <String>[];
    for (final r in rows) {
      final live = await this.live(r);
      final receipt = live.receipt;
      final skipped = {
        for (final id in (receipt['skipped'] as List? ?? const [])) id as int,
      };
      final skippedNames = skipped.isEmpty
          ? const <String>[]
          : (await (db.select(
              db.taskTable,
            )..where((t) => t.id.isIn(skipped))).get()).map((t) => t.title);
      out.add(
        [
          '${planName(r.title, r.startsAt)} (${DateFormat('EEE d MMM').format(r.startsAt)}): '
              '${live.done} of ${live.total} done',
          if (skippedNames.isNotEmpty) 'skipped ${skippedNames.join(', ')}',
        ].join('; '),
      );
    }
    return out;
  }

  /// The plan [id] as it is now, or null when it's gone.
  Future<LivePlan?> byId(String id) async {
    final row = await (db.select(
      db.buddyPlanTable,
    )..where((p) => p.id.equals(id) & p.deletedAt.isNull())).getSingleOrNull();
    return row == null ? null : live(row);
  }
}

final buddyPlansProvider = Provider<BuddyPlans>(
  (ref) => BuddyPlans(ref.watch(databaseProvider)),
);

/// The lengths they usually choose, for the on-phone planner.
final buddyUsualLengthsProvider = FutureProvider.autoDispose<Map<String, int>>(
  (ref) => ref.watch(buddyPlansProvider).usualLengths(),
);

/// Plans in today and tomorrow, kept fresh as plans and to-dos change.
final buddyLivePlansProvider = StreamProvider.autoDispose<List<LivePlan>>((
  ref,
) async* {
  final db = ref.watch(databaseProvider);
  final store = ref.watch(buddyPlansProvider);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final rows = store.watchBetween(today, today.add(const Duration(days: 2)));
  // Re-read when to-dos change too (a step ticked off in Things).
  final tasks = db.tableUpdates(
    TableUpdateQuery.onTableName(db.taskTable.actualTableName),
  );
  var latest = const <BuddyPlanRow>[];
  Future<List<LivePlan>> read() async => [
    for (final r in latest) await store.live(r),
  ];
  await for (final event in _merge(rows, tasks)) {
    if (event is List<BuddyPlanRow>) latest = event;
    yield await read();
  }
});

/// The plan for right now: one that is under way, else the next one today.
/// Null when there is none or it's all done and over.
final buddyNowPlanProvider = Provider.autoDispose<LivePlan?>((ref) {
  final plans = ref.watch(buddyLivePlansProvider).value ?? const [];
  return nowPlan(plans, DateTime.now());
});

/// Pure: which of [plans] Home shows at [now]: one under way or still to
/// come today; else, for the rest of the day, the last one that ended (as a
/// recap with "Plan tomorrow").
LivePlan? nowPlan(List<LivePlan> plans, DateTime now) {
  final endOfDay = DateTime(now.year, now.month, now.day + 1);
  final today = DateTime(now.year, now.month, now.day);
  LivePlan? recap;
  for (final p in plans) {
    if (p.total == 0) continue;
    final over = !p.endsAt.isAfter(now) || p.finished;
    if (!over) {
      if (p.row.startsAt.isBefore(endOfDay)) return p;
      continue;
    }
    if (!p.endsAt.isBefore(today) &&
        (recap == null || p.endsAt.isAfter(recap.endsAt))) {
      recap = p;
    }
  }
  return recap;
}

/// Whether Home shows [plan] as a recap (done, or its time is up).
bool isRecap(LivePlan plan, DateTime now) =>
    plan.finished || !plan.endsAt.isAfter(now);

/// Where an unfinished plan stands: "2 missed · Next: DSA at 7:00 pm", or
/// "Now: Gym" while its time is on.
String planNowLine(LivePlan plan, DateTime now) {
  final missed = plan.missed(now).length;
  final s = plan.upNext(now);
  return [
    if (missed > 0) '$missed missed',
    if (s != null)
      s.at == null
          ? 'Next: ${s.title}'
          : s.at!.isAfter(now)
          ? 'Next: ${s.title} at ${DateFormat('h:mm a').format(s.at!).toLowerCase()}'
          : 'Now: ${s.title}',
  ].join(' · ');
}

/// Titles of to-dos that belong to a plan, for the plan mark in Things.
final buddyPlanTaskIdsProvider = Provider.autoDispose<Map<int, String>>((ref) {
  final plans = ref.watch(buddyLivePlansProvider).value ?? const [];
  return {
    for (final p in plans)
      for (final s in p.steps)
        if (s.taskId != null) s.taskId!: p.title,
  };
});

Stream<Object> _merge(Stream<Object> a, Stream<Object> b) async* {
  final controller = StreamController<Object>();
  final subs = [
    a.listen(controller.add, onError: controller.addError),
    b.listen(controller.add, onError: controller.addError),
  ];
  try {
    yield* controller.stream;
  } finally {
    for (final s in subs) {
      await s.cancel();
    }
    await controller.close();
  }
}
