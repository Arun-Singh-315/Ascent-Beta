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

  /// The same for a wake-up before a train or bus arrives.
  static const _wake = 'wake';

  /// What was decided about a ticket or the room; never shown in the lists.
  static const _leg = 'leg';

  /// Done again every day of the trip, so a new day starts them open.
  static const _daily = {'dose', 'charge'};

  SimpleSelectStatement<$TripCheckTableTable, TripCheckRow> _of(String trip) =>
      db.select(db.tripCheckTable)
        ..where(
          (c) =>
              c.tripId.equals(trip) &
              c.deletedAt.isNull() &
              c.phase.isNotIn(const [_nudge, _wake, _leg]),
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
        if (const [_nudge, _wake, _leg].contains(c.phase) ||
            c.deletedAt != null) {
          continue;
        }
        if (c.doneAt != null || c.personId != null) continue;
        await (db.delete(
          db.tripCheckTable,
        )..where((x) => x.id.equals(c.id))).go();
      }
    });
    await _moveNudge(p);
    // Booked after all: nothing left to remind about.
    final rides = ridesOf(p);
    for (final (leg, b) in [
      (TripLeg.go, rides.there),
      (TripLeg.back, rides.back),
      (TripLeg.stay, roomOf(p.bookings)),
    ]) {
      if (b != null) await choose(trip, leg, null);
    }
  }

  // ── Tickets and the room: not needed, or later ──────────────────────────

  Future<TripCheckRow?> _legRow(String trip, TripLeg leg) =>
      (db.select(db.tripCheckTable)..where(
            (c) =>
                c.tripId.equals(trip) &
                c.key.equals('$_leg:${leg.name}') &
                c.deletedAt.isNull(),
          ))
          .getSingleOrNull();

  Stream<Map<TripLeg, LegChoice>> watchChoices(String trip) =>
      (db.select(db.tripCheckTable)..where(
            (c) =>
                c.tripId.equals(trip) &
                c.phase.equals(_leg) &
                c.deletedAt.isNull(),
          ))
          .watch()
          .map(
            (rows) => {
              for (final r in rows)
                TripLeg.values.byName(r.key!.split(':').last): LegChoice.values
                    .byName(r.title),
            },
          );

  /// Keeps what was decided about one leg; null takes it back. The reminder
  /// of an earlier "later" goes with it.
  Future<void> choose(
    String trip,
    TripLeg leg,
    LegChoice? choice, {
    int? reminder,
  }) => db.transaction(() async {
    final old = await _legRow(trip, leg);
    if (old != null) {
      if (old.reminderId case final r?) await db.reminderDao.deleteReminder(r);
      await (db.delete(
        db.tripCheckTable,
      )..where((c) => c.id.equals(old.id))).go();
    }
    if (choice == null) return;
    final now = clock();
    await db
        .into(db.tripCheckTable)
        .insert(
          TripCheckTableCompanion.insert(
            id: newUuid(),
            tripId: trip,
            phase: _leg,
            key: Value('$_leg:${leg.name}'),
            title: choice.name,
            reminderId: Value(reminder),
            createdAt: now,
            updatedAt: now,
          ),
        );
  });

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

  // ── A deleted trip, back ────────────────────────────────────────────────

  /// Brings back everything [TravelService.deleteTrip] took at [at], with its
  /// reminders set again.
  Future<void> restoreTrip(String trip, DateTime at) async {
    const back = Value<DateTime?>(null);
    final now = Value(clock());
    await db.transaction(() async {
      await (db.update(db.tripTable)..where((t) => t.id.equals(trip))).write(
        TripTableCompanion(deletedAt: back, updatedAt: now),
      );
      await (db.update(db.tripExpenseTable)
            ..where((t) => t.tripId.equals(trip) & t.deletedAt.equals(at)))
          .write(TripExpenseTableCompanion(deletedAt: back, updatedAt: now));
      // Its places were set free at that same moment.
      await (db.update(db.visitTable)
            ..where((v) => v.tripId.isNull() & v.updatedAt.equals(at)))
          .write(VisitTableCompanion(tripId: Value(trip), updatedAt: now));
      await (db.update(db.tripStopTable)
            ..where((t) => t.tripId.equals(trip) & t.deletedAt.equals(at)))
          .write(TripStopTableCompanion(deletedAt: back, updatedAt: now));
      await (db.update(db.tripPlanTable)
            ..where((t) => t.id.equals(trip) & t.deletedAt.equals(at)))
          .write(TripPlanTableCompanion(deletedAt: back, updatedAt: now));
      await (db.update(db.tripPointTable)
            ..where((t) => t.tripId.equals(trip) & t.deletedAt.equals(at)))
          .write(TripPointTableCompanion(deletedAt: back, updatedAt: now));
      await (db.update(db.tripDayTable)
            ..where((t) => t.tripId.equals(trip) & t.deletedAt.equals(at)))
          .write(TripDayTableCompanion(deletedAt: back, updatedAt: now));
      await (db.update(db.bookingFileTable)
            ..where((t) => t.deletedAt.equals(at)))
          .write(BookingFileTableCompanion(deletedAt: back, updatedAt: now));
      await (db.update(db.bookingTable)
            ..where((t) => t.tripId.equals(trip) & t.deletedAt.equals(at)))
          .write(BookingTableCompanion(deletedAt: back, updatedAt: now));
      await (db.update(db.tripCheckTable)
            ..where((t) => t.tripId.equals(trip) & t.deletedAt.equals(at)))
          .write(TripCheckTableCompanion(deletedAt: back, updatedAt: now));
      await plans.travel.moneyInStep(trip: trip);
    });
    for (final b in await plans.bookings.bookings(tripId: trip)) {
      if (b.row.reminderId != null) {
        await plans.bookings.setReminder(b.id, on: true);
      }
      final wake = await _wakeRow(b.id).getSingleOrNull();
      if (wake?.reminderId != null) {
        await setWake(trip, b.id, wake!.title, b.row.endAt);
      }
    }
    if ((await _nudgeRow(trip))?.reminderId != null) {
      await setNudge(trip, on: true);
    }
    for (final leg in TripLeg.values) {
      if ((await _legRow(trip, leg))?.reminderId != null) {
        await askLater(trip, leg.what, leg: leg);
      }
    }
  }

  // ── Wake me before it arrives ───────────────────────────────────────────

  SimpleSelectStatement<$TripCheckTableTable, TripCheckRow> _wakeRow(
    String booking,
  ) =>
      db.select(db.tripCheckTable)
        ..where((c) => c.key.equals('$_wake:$booking') & c.deletedAt.isNull());

  /// When it will ring, or null when it is off.
  Stream<DateTime?> watchWake(String booking) =>
      _wakeRow(booking).watchSingleOrNull().asyncMap((c) async {
        if (c?.reminderId == null) return null;
        final r = await (db.select(
          db.reminderTable,
        )..where((x) => x.id.equals(c!.reminderId!))).getSingleOrNull();
        return r?.scheduledAt;
      });

  /// An alarm half an hour before [arrives]. It is set by the clock first,
  /// so it rings even if the phone loses its location; [moveWake] keeps it
  /// right when the train runs late. False when that time has passed.
  Future<bool> setWake(
    String trip,
    String booking,
    String place,
    DateTime? arrives,
  ) async {
    final old = await _wakeRow(booking).getSingleOrNull();
    if (old?.reminderId case final r?) await db.reminderDao.deleteReminder(r);
    final now = clock();
    var at = arrives?.subtract(const Duration(minutes: 30));
    if (at != null && !at.isAfter(now)) {
      // Nearly there already: ring in a minute, unless it has arrived.
      at = arrives!.isAfter(now) ? now.add(const Duration(minutes: 1)) : null;
    }
    final made = at == null
        ? null
        : await db.reminderDao.insertReminder(
            ReminderTableCompanion.insert(
              title: 'Wake up, $place is near',
              scheduledAt: at,
              alarmEnabled: const Value(true),
              alertSyncPending: const Value(true),
            ),
          );
    if (old == null) {
      await db
          .into(db.tripCheckTable)
          .insert(
            TripCheckTableCompanion.insert(
              id: newUuid(),
              tripId: trip,
              phase: _wake,
              key: Value('$_wake:$booking'),
              title: place,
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

  /// Follows the train: a new arrival time moves the alarm, unless it has
  /// already rung. Later by less than ten minutes is left alone; earlier
  /// never is.
  Future<void> moveWake(String trip, String booking, DateTime arrives) async {
    final row = await _wakeRow(booking).getSingleOrNull();
    if (row?.reminderId == null) return;
    final r = await (db.select(
      db.reminderTable,
    )..where((x) => x.id.equals(row!.reminderId!))).getSingleOrNull();
    if (r == null || !r.scheduledAt.isAfter(clock())) return;
    final want = arrives.subtract(const Duration(minutes: 30));
    final move = want.difference(r.scheduledAt).inMinutes;
    if (move > -2 && move < 10) return;
    await setWake(trip, booking, row!.title, arrives);
  }

  /// "Did it go through?", asked again at nine this evening (or tomorrow's,
  /// once nine has passed). With [leg] the trip shows it as left for later.
  Future<DateTime> askLater(String trip, String what, {TripLeg? leg}) async {
    final p = await plans.plan(trip);
    final now = clock();
    var at = DateTime(now.year, now.month, now.day, 21);
    if (!at.isAfter(now.add(const Duration(minutes: 10)))) {
      at = DateTime(now.year, now.month, now.day + 1, 9);
    }
    final reminder = await db.reminderDao.insertReminder(
      ReminderTableCompanion.insert(
        title: 'Book $what for ${p?.trip.trip.name ?? 'your trip'}',
        scheduledAt: at,
        alertSyncPending: const Value(true),
      ),
    );
    if (leg != null) {
      await choose(trip, leg, LegChoice.later, reminder: reminder);
    }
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

/// What was decided about each ticket and the room, where nothing is booked.
final tripChoicesProvider = StreamProvider.autoDispose
    .family<Map<TripLeg, LegChoice>, String>(
      (ref, id) => ref.watch(tripCheckServiceProvider).watchChoices(id),
    );

final tripWakeProvider = StreamProvider.autoDispose.family<DateTime?, String>(
  (ref, booking) => ref.watch(tripCheckServiceProvider).watchWake(booking),
);

final tripNudgeProvider = StreamProvider.autoDispose.family<bool, String>(
  (ref, id) => ref.watch(tripCheckServiceProvider).watchNudge(id),
);
