import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import '../utils/uuid.dart';
import 'trip_plan_service.dart';
import 'trip_ready.dart';

/// A trip's lists: what it suggests, what was added, who does what.
class TripCheckService {
  TripCheckService(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now,
      plans = TripPlanService(db, clock: clock);
  final AppDatabase db;
  final DateTime Function() clock;
  final TripPlanService plans;

  /// The row that carries the evening-before reminder; never shown.
  static const _nudge = 'nudge';

  /// Done again every day of the trip, so a new day starts them open.
  static const _daily = {'dose', 'charge'};

  SimpleSelectStatement<$TripCheckTableTable, TripCheckRow> _of(String trip) =>
      db.select(db.tripCheckTable)
        ..where(
          (c) =>
              c.tripId.equals(trip) &
              c.deletedAt.isNull() &
              c.phase.equals(_nudge).not(),
        )
        ..orderBy([(c) => OrderingTerm.asc(c.position)]);

  Future<List<TripCheckRow>> checks(String trip) => _of(trip).get();
  Stream<List<TripCheckRow>> watch(String trip) => _of(trip).watch();

  Future<int> _medicines() async {
    final rows = await db.medicineDao.watchActiveMedicines().first;
    return rows.length;
  }

  /// Brings the suggestions up to date with the plan. What was ticked,
  /// given to someone, written by hand or left out stays as it is.
  Future<void> ensure(String trip) async {
    final p = await plans.plan(trip);
    if (p == null) return;
    final ideas = checkIdeas(p, medicines: await _medicines());
    await db.transaction(() async {
      final have = {
        for (final c in await (db.select(
          db.tripCheckTable,
        )..where((c) => c.tripId.equals(trip) & c.key.isNotNull())).get())
          c.key!: c,
      };
      final now = clock();
      for (final (n, i) in ideas.indexed) {
        final old = have.remove(i.key);
        if (old == null) {
          await db
              .into(db.tripCheckTable)
              .insert(
                TripCheckTableCompanion.insert(
                  id: newUuid(),
                  tripId: trip,
                  phase: i.phase.name,
                  key: Value(i.key),
                  title: i.title,
                  position: Value(n),
                  createdAt: now,
                  updatedAt: now,
                ),
              );
        } else if (old.title != i.title || old.position != n) {
          await _edit(
            old.id,
            TripCheckTableCompanion(title: Value(i.title), position: Value(n)),
          );
        }
        if (old?.doneAt case final d?
            when _daily.contains(i.key) &&
                DateTime(d.year, d.month, d.day) !=
                    DateTime(now.year, now.month, now.day)) {
          await tick(old!.id, done: false);
        }
      }
      // The rain went away, so does the umbrella, unless someone has it.
      for (final c in have.values) {
        if (c.phase == _nudge || c.deletedAt != null) continue;
        if (c.doneAt != null || c.personId != null) continue;
        await (db.delete(
          db.tripCheckTable,
        )..where((x) => x.id.equals(c.id))).go();
      }
    });
    await _moveNudge(p);
  }

  Future<void> _edit(String id, TripCheckTableCompanion c) =>
      (db.update(db.tripCheckTable)..where((x) => x.id.equals(id))).write(
        c.copyWith(updatedAt: Value(clock())),
      );

  Future<void> tick(String id, {required bool done}) =>
      _edit(id, TripCheckTableCompanion(doneAt: Value(done ? clock() : null)));

  /// Null gives it back to nobody in particular.
  Future<void> give(String id, String? person) =>
      _edit(id, TripCheckTableCompanion(personId: Value(person)));

  Future<void> add(String trip, CheckPhase phase, String title) async {
    final t = title.trim();
    if (t.isEmpty) return;
    final now = clock();
    await db
        .into(db.tripCheckTable)
        .insert(
          TripCheckTableCompanion.insert(
            id: newUuid(),
            tripId: trip,
            phase: phase.name,
            title: '${t[0].toUpperCase()}${t.substring(1)}',
            position: const Value(500),
            createdAt: now,
            updatedAt: now,
          ),
        );
  }

  Future<void> remove(String id, {bool undo = false}) => _edit(
    id,
    TripCheckTableCompanion(deletedAt: Value(undo ? null : clock())),
  );

  // ── The evening before ──────────────────────────────────────────────────

  Future<TripCheckRow?> _nudgeRow(String trip) =>
      (db.select(db.tripCheckTable)
            ..where((c) => c.tripId.equals(trip) & c.phase.equals(_nudge)))
          .getSingleOrNull();

  Stream<bool> watchNudge(String trip) =>
      (db.select(db.tripCheckTable)
            ..where((c) => c.tripId.equals(trip) & c.phase.equals(_nudge)))
          .watchSingleOrNull()
          .map((c) => c?.reminderId != null);

  /// Half past eight the evening before leaving.
  static DateTime nudgeAt(TripPlan p) {
    final from = leaveBy(p)?.at ?? p.start;
    return DateTime(from.year, from.month, from.day - 1, 20, 30);
  }

  /// False when that evening has already passed.
  Future<bool> setNudge(String trip, {required bool on}) async {
    final p = await plans.plan(trip);
    if (p == null) return false;
    final old = await _nudgeRow(trip);
    if (old?.reminderId case final r?) await db.reminderDao.deleteReminder(r);
    final at = nudgeAt(p);
    int? made;
    if (on && at.isAfter(clock())) {
      made = await db.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: 'Last check for ${p.trip.trip.name}',
          scheduledAt: at,
          alertSyncPending: const Value(true),
        ),
      );
    }
    final now = clock();
    if (old == null) {
      await db
          .into(db.tripCheckTable)
          .insert(
            TripCheckTableCompanion.insert(
              id: newUuid(),
              tripId: trip,
              phase: _nudge,
              key: const Value(_nudge),
              title: '',
              reminderId: Value(made),
              createdAt: now,
              updatedAt: now,
            ),
          );
    } else {
      await _edit(old.id, TripCheckTableCompanion(reminderId: Value(made)));
    }
    return made != null;
  }

  /// New dates or an earlier train move the reminder along.
  Future<void> _moveNudge(TripPlan p) async {
    final row = await _nudgeRow(p.id);
    if (row?.reminderId == null) return;
    final r = await (db.select(
      db.reminderTable,
    )..where((r) => r.id.equals(row!.reminderId!))).getSingleOrNull();
    if (r == null || r.scheduledAt != nudgeAt(p)) {
      await setNudge(p.id, on: r != null);
    }
  }

  /// "Did it go through?", asked again at nine this evening (or tomorrow's,
  /// once nine has passed).
  Future<DateTime> askLater(String trip, String what) async {
    final p = await plans.plan(trip);
    final now = clock();
    var at = DateTime(now.year, now.month, now.day, 21);
    if (!at.isAfter(now.add(const Duration(minutes: 10)))) {
      at = DateTime(now.year, now.month, now.day + 1, 9);
    }
    await db.reminderDao.insertReminder(
      ReminderTableCompanion.insert(
        title: 'Book $what for ${p?.trip.trip.name ?? 'your trip'}',
        scheduledAt: at,
        alertSyncPending: const Value(true),
      ),
    );
    return at;
  }
}

final tripCheckServiceProvider = Provider<TripCheckService>(
  (ref) => TripCheckService(ref.watch(databaseProvider)),
);

/// The lists of one trip, brought up to date when first looked at.
final tripChecksProvider = StreamProvider.autoDispose
    .family<List<TripCheckRow>, String>((ref, id) async* {
      final s = ref.watch(tripCheckServiceProvider);
      // Again whenever the plan changes: weather, places, tickets.
      ref.watch(tripPlanProvider(id));
      await s.ensure(id);
      yield* s.watch(id);
    });

final tripNudgeProvider = StreamProvider.autoDispose.family<bool, String>(
  (ref, id) => ref.watch(tripCheckServiceProvider).watchNudge(id),
);
