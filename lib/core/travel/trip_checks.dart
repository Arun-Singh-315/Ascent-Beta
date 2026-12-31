import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import '../utils/uuid.dart';
import 'trip_facts.dart';
import 'trip_plan_service.dart';
import 'trip_ready.dart';

/// One reminder of a trip; [at] is null while it is switched off.
typedef TripReminder = ({String id, String title, DateTime? at, bool mine});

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

  /// Something to be reminded of before or during the trip; its title and
  /// time, never shown in the lists.
  static const _remind = 'remind';

  /// Rows that carry something for the app itself.
  static const _hidden = [_nudge, _wake, _leg, _remind];

  /// Done again every day of the trip, so a new day starts them open.
  static const _daily = {'dose', 'charge'};

  SimpleSelectStatement<$TripCheckTableTable, TripCheckRow> _of(String trip) =>
      db.select(db.tripCheckTable)
        ..where(
          (c) =>
              c.tripId.equals(trip) &
              c.deletedAt.isNull() &
              c.phase.isNotIn(_hidden),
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
        if (_hidden.contains(c.phase) || c.deletedAt != null) continue;
        if (c.doneAt != null || c.personId != null) continue;
        await (db.delete(
          db.tripCheckTable,
        )..where((x) => x.id.equals(c.id))).go();
      }
    });
    await _moveNudge(p);
    await _moveReminders(p);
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

  /// Going by [way], said by the person. Their own car needs no ticket; the
  /// plan's guess alone never decides that.
  Future<void> goBy(String trip, TripWay way) async {
    await plans.setWay(trip, way);
    final drive = way == TripWay.drive;
    final said = (await _legRow(trip, TripLeg.go))?.title;
    if (drive || said == LegChoice.own.name) {
      await choose(trip, TripLeg.go, drive ? LegChoice.own : null);
    }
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

  // ── Other reminders, which show in Things on their day ──────────────────

  Future<List<TripCheckRow>> _remindRows(String trip) =>
      (db.select(db.tripCheckTable)..where(
            (c) =>
                c.tripId.equals(trip) &
                c.phase.equals(_remind) &
                c.deletedAt.isNull(),
          ))
          .get();

  /// Every reminder this trip has, soonest first; one switched off has no
  /// time.
  Stream<List<TripReminder>> watchReminders(String trip) =>
      (db.select(db.tripCheckTable).join([
            leftOuterJoin(
              db.reminderTable,
              db.reminderTable.id.equalsExp(db.tripCheckTable.reminderId),
            ),
          ])..where(
            db.tripCheckTable.tripId.equals(trip) &
                db.tripCheckTable.phase.equals(_remind) &
                db.tripCheckTable.deletedAt.isNull(),
          ))
          .watch()
          .map(
            (rows) => [
              for (final r in rows)
                (
                  id: r.readTable(db.tripCheckTable).id,
                  title: r.readTable(db.tripCheckTable).title,
                  at: r.readTableOrNull(db.reminderTable)?.scheduledAt,
                  mine: r.readTable(db.tripCheckTable).key == null,
                ),
            ]..sort((a, b) => _when(a).compareTo(_when(b))),
          );

  static DateTime _when(TripReminder r) => r.at ?? DateTime(9999);

  /// Sets what this trip itself calls for, once: switched off, it stays off.
  Future<void> setReminders(String trip) => db.transaction(() async {
    final p = await plans.plan(trip);
    if (p == null || !p.start.isAfter(clock())) return;
    final have = {for (final r in await _remindRows(trip)) r.key};
    for (final i in remindIdeas(p, medicines: await _medicines())) {
      if (have.contains('$_remind:${i.key}')) continue;
      final at = _ahead(i.at, p.start);
      if (at != null) await _addReminder(p, i.title, at, key: i.key);
    }
    if (await _nudgeRow(trip) == null) await setNudge(trip, on: true);
  });

  /// [at], or this evening when that has passed; null once it is too late.
  DateTime? _ahead(DateTime at, DateTime before) {
    final now = clock(), soon = now.add(const Duration(minutes: 10));
    if (at.isAfter(soon)) return at;
    for (final h in const [18, 20, 21]) {
      final t = DateTime(now.year, now.month, now.day, h);
      if (t.isAfter(soon) && t.isBefore(before)) return t;
    }
    return null;
  }

  /// Something of one's own. False when [at] has passed.
  Future<bool> remindMe(String trip, String what, DateTime at) async {
    final t = what.trim();
    final p = await plans.plan(trip);
    if (p == null || t.isEmpty || !at.isAfter(clock())) return false;
    await _addReminder(p, '${t[0].toUpperCase()}${t.substring(1)}', at);
    return true;
  }

  Future<int> _ring(TripPlan p, String title, DateTime at) =>
      db.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: '${p.trip.trip.name}: $title',
          scheduledAt: at,
          alertSyncPending: const Value(true),
        ),
      );

  Future<void> _addReminder(
    TripPlan p,
    String title,
    DateTime at, {
    String? key,
  }) async {
    final now = clock();
    final made = await _ring(p, title, at);
    await db
        .into(db.tripCheckTable)
        .insert(
          TripCheckTableCompanion.insert(
            id: newUuid(),
            tripId: p.id,
            phase: _remind,
            key: Value(key == null ? null : '$_remind:$key'),
            title: title,
            // How long before the trip starts, so it can be set again, and
            // the day it was counted from.
            position: Value(p.start.difference(at).inMinutes),
            doneAt: Value(p.start),
            reminderId: Value(made),
            createdAt: now,
            updatedAt: now,
          ),
        );
  }

  /// On again at its own time; false when that has passed.
  Future<bool> switchReminder(String id, {required bool on}) async {
    final row = await (db.select(
      db.tripCheckTable,
    )..where((c) => c.id.equals(id))).getSingleOrNull();
    final p = row == null ? null : await plans.plan(row.tripId);
    if (row == null || p == null) return false;
    if (row.reminderId case final r?) await db.reminderDao.deleteReminder(r);
    final at = _ahead(
      p.start.subtract(Duration(minutes: row.position)),
      p.start,
    );
    final made = on && at != null ? await _ring(p, row.title, at) : null;
    await _edit(id, TripCheckTableCompanion(reminderId: Value(made)));
    return made != null;
  }

  /// New dates carry the reminders along, each as many days before as it was.
  Future<void> _moveReminders(TripPlan p) => db.transaction(() async {
    for (final r in await _remindRows(p.id)) {
      if (r.doneAt == null || r.doneAt == p.start) continue;
      final ring = r.reminderId == null
          ? null
          : await db.reminderDao.getReminderById(r.reminderId!);
      int? made;
      if (ring != null) {
        await db.reminderDao.deleteReminder(ring.id);
        // From where it stands now, so a time changed by hand is kept.
        final at = _ahead(
          ring.scheduledAt.add(p.start.difference(r.doneAt!)),
          p.start,
        );
        if (at != null) made = await _ring(p, r.title, at);
      }
      await _edit(
        r.id,
        TripCheckTableCompanion(
          reminderId: Value(made),
          doneAt: Value(p.start),
        ),
      );
    }
  });

  // ── Two trips become one ────────────────────────────────────────────────

  /// Moves what was written, ticked or set by hand from one trip's lists
  /// into another's; what the trip suggests is worked out again.
  Future<void> joinLists(String to, String from, DateTime start) async {
    final now = Value(clock());
    final rows = await (db.select(
      db.tripCheckTable,
    )..where((c) => c.tripId.equals(from) & c.deletedAt.isNull())).get();
    final have = {
      for (final c in await (db.select(
        db.tripCheckTable,
      )..where((c) => c.tripId.equals(to) & c.deletedAt.isNull())).get())
        ?c.key,
    };
    // The way home is now the second trip's.
    final home = '$_leg:${TripLeg.back.name}';
    final back = rows.where((r) => r.key == home).firstOrNull;
    await choose(to, TripLeg.back, null);
    have.remove(home);
    for (final r in rows) {
      final ring = r.reminderId == null
          ? null
          : await db.reminderDao.getReminderById(r.reminderId!);
      final stays =
          r.phase != _nudge &&
          (r.phase != _leg || r == back) &&
          // Its own reminders, but not a second "stop milk".
          (r.key == null || !have.contains(r.key)) &&
          (r.phase != _remind || r.key == null);
      if (!stays) {
        if (ring != null) await db.reminderDao.deleteReminder(ring.id);
        await _edit(r.id, TripCheckTableCompanion(deletedAt: now));
        continue;
      }
      await _edit(
        r.id,
        TripCheckTableCompanion(
          tripId: Value(to),
          position: r.phase == _remind && ring != null
              ? Value(start.difference(ring.scheduledAt).inMinutes)
              : const Value.absent(),
          doneAt: r.phase == _remind ? Value(start) : const Value.absent(),
        ),
      );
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
      // Only restore files belonging to this trip's bookings.
      final tripBookings = await (db.select(
        db.bookingTable,
      )..where((t) => t.tripId.equals(trip) & t.deletedAt.equals(at))).get();
      final bookingIds = tripBookings.map((b) => b.id).toList();
      if (bookingIds.isNotEmpty) {
        await (db.update(db.bookingFileTable)..where(
              (t) => t.bookingId.isIn(bookingIds) & t.deletedAt.equals(at),
            ))
            .write(BookingFileTableCompanion(deletedAt: back, updatedAt: now));
      }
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
    for (final r in await _remindRows(trip)) {
      if (r.reminderId != null) await switchReminder(r.id, on: true);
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

  /// A trip saved without answering anything more: the way there, the way
  /// home and the room are asked about once, when it is time, in one
  /// reminder ("Goa: getting there and a room"). Ten days before at 7 pm;
  /// this evening (or tomorrow morning) when the trip is nearer than that.
  /// Each open one shows as left for later; ones already answered stay as
  /// they are. Null when nothing is open.
  Future<DateTime?> askWhenDue(String trip) async {
    final p = await plans.plan(trip);
    if (p == null) return null;
    final open = [
      for (final leg in TripLeg.values)
        if (await _legRow(trip, leg) == null) leg,
    ];
    if (open.isEmpty) return null;
    final now = clock(), soon = now.add(const Duration(minutes: 10));
    var at = DateTime(p.start.year, p.start.month, p.start.day - 10, 19);
    if (!at.isAfter(soon)) at = DateTime(now.year, now.month, now.day, 21);
    if (!at.isAfter(soon)) at = DateTime(now.year, now.month, now.day + 1, 9);
    final room = open.contains(TripLeg.stay);
    final way = open.any((l) => l != TripLeg.stay);
    final what = [if (way) 'getting there', if (room) 'a room'].join(' and ');
    final reminder = await db.reminderDao.insertReminder(
      ReminderTableCompanion.insert(
        title: '${p.trip.trip.name}: $what',
        scheduledAt: at,
        alertSyncPending: const Value(true),
      ),
    );
    // One reminder for all of them, kept by the first; answering that one
    // ends the reminder, and the trip still shows the rest as left for later.
    for (final (i, leg) in open.indexed) {
      await choose(
        trip,
        leg,
        LegChoice.later,
        reminder: i == 0 ? reminder : null,
      );
    }
    return at;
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

  /// Pushes unfinished checklist items from [items] into Things (`TaskTable`)
  /// scheduled on [forDay] so they show up right in that day's To-do list.
  /// Deduplicates against existing open tasks with the same title & date.
  /// Returns the newly inserted task IDs so callers can offer Undo.
  Future<List<int>> pushToThings({
    required String tripName,
    required List<TripCheckRow> items,
    required DateTime forDay,
  }) => db.transaction(() async {
    final day = DateTime(forDay.year, forDay.month, forDay.day);
    final open = items
        .where((r) => r.doneAt == null && r.deletedAt == null)
        .toList();
    if (open.isEmpty) return const <int>[];

    final existingRows =
        await (db.select(db.taskTable)..where(
              (t) => t.isArchived.equals(false) & t.plannedDate.equals(day),
            ))
            .get();
    final existingTitles = {
      for (final t in existingRows) t.title.trim().toLowerCase(),
    };

    final prefix = tripName.trim();
    final created = <int>[];
    for (final r in open) {
      final rawTitle = prefix.isEmpty
          ? r.title.trim()
          : '$prefix: ${r.title.trim()}';
      final title = rawTitle.length > 300
          ? rawTitle.substring(0, 300)
          : rawTitle;
      if (existingTitles.contains(title.toLowerCase())) continue;
      final id = await db.taskDao.insertTask(
        TaskTableCompanion.insert(
          title: title,
          plannedDate: Value(day),
          notes: Value(
            prefix.isEmpty ? 'From Travel checklist' : 'From $prefix checklist',
          ),
        ),
      );
      created.add(id);
      existingTitles.add(title.toLowerCase());
    }
    return created;
  });

  /// Deletes tasks previously added by [pushToThings] (used for Undo).
  Future<void> removePushedTasks(List<int> ids) async {
    for (final id in ids) {
      await db.taskDao.deleteTask(id);
    }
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

final tripRemindersProvider = StreamProvider.autoDispose
    .family<List<TripReminder>, String>(
      (ref, id) => ref.watch(tripCheckServiceProvider).watchReminders(id),
    );

final tripWakeProvider = StreamProvider.autoDispose.family<DateTime?, String>(
  (ref, booking) => ref.watch(tripCheckServiceProvider).watchWake(booking),
);

final tripNudgeProvider = StreamProvider.autoDispose.family<bool, String>(
  (ref, id) => ref.watch(tripCheckServiceProvider).watchNudge(id),
);
