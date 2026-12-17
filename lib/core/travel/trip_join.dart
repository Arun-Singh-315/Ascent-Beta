import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import 'travel_service.dart';
import 'trip_checks.dart';
import 'trip_facts.dart';

/// Makes one trip out of two that belong together. Everything in the second
/// moves into the first: tickets, places, people, bills, photos, the path
/// and its own list items. Nothing is thrown away, and Undo puts both back
/// exactly as they were.
class TripJoin {
  TripJoin(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now,
      travel = TravelService(db, clock: clock),
      checks = TripCheckService(db, clock: clock);
  final AppDatabase db;
  final DateTime Function() clock;
  final TravelService travel;
  final TripCheckService checks;

  Future<({String id, String name, Future<void> Function() undo})> join(
    String a,
    String b,
  ) async {
    final one = await travel.trip(a), two = await travel.trip(b);
    if (one == null || two == null || a == b) {
      throw ArgumentError('That trip is no longer there.');
    }
    final s1 = one.trip.startDay, s2 = two.trip.startDay;
    if (s1 == null || s2 == null) throw ArgumentError('Pick its days first.');
    // The one that starts first stays, so its way there stays too.
    final (keep, gone) = s2.isBefore(s1) ? (two, one) : (one, two);
    final name = keep.trip.name == gone.trip.name
        ? keep.trip.name
        : '${keep.trip.name} and ${gone.trip.name}';

    final before = await _snapshot([keep.id, gone.id]);
    await db.transaction(() => _move(keep, gone, name));
    await travel.moneyInStep(trip: keep.id);
    return (
      id: keep.id,
      name: name,
      undo: () async {
        await db.transaction(() async {
          // Reminders made since the join are not in the picture from before.
          for (final id in await _rings([keep.id, gone.id])) {
            await db.reminderDao.deleteReminder(id);
          }
          for (final put in before) {
            await put();
          }
        });
        await travel.moneyInStep(trip: keep.id);
        await travel.moneyInStep(trip: gone.id);
      },
    );
  }

  Future<void> _move(TripView keep, TripView gone, String name) async {
    final now = clock(), from = gone.id, to = keep.id;
    final at = Value(now), into = Value(to), away = Value<DateTime?>(now);

    DateTime end(TripView t) => t.trip.endDay ?? t.trip.startDay!;
    final last = end(gone).isAfter(end(keep)) ? end(gone) : end(keep);
    final budgets = [keep.trip.budget, gone.trip.budget].nonNulls;
    await (db.update(db.tripTable)..where((t) => t.id.equals(to))).write(
      TripTableCompanion(
        name: Value(name),
        endDay: Value(last),
        budget: Value(budgets.isEmpty ? null : budgets.reduce((a, b) => a + b)),
        updatedAt: at,
      ),
    );

    // The same person on both trips becomes one.
    String key(TripPersonRow p) => p.isMe ? '' : p.name.trim().toLowerCase();
    final here = {for (final p in keep.people) key(p): p.id};
    for (final p in gone.people) {
      final same = here[key(p)];
      final mine = db.update(db.tripPersonTable)
        ..where((x) => x.id.equals(p.id));
      if (same == null) {
        await mine.write(TripPersonTableCompanion(tripId: into, updatedAt: at));
        continue;
      }
      await mine.write(
        TripPersonTableCompanion(deletedAt: away, updatedAt: at),
      );
      await (db.update(db.tripExpenseTable)
            ..where((x) => x.paidBy.equals(p.id)))
          .write(TripExpenseTableCompanion(paidBy: Value(same), updatedAt: at));
      await (db.update(db.tripShareTable)
            ..where((x) => x.personId.equals(p.id)))
          .write(TripShareTableCompanion(personId: Value(same), updatedAt: at));
      await (db.update(
        db.visitPersonTable,
      )..where((x) => x.personId.equals(p.id))).write(
        VisitPersonTableCompanion(personId: Value(same), updatedAt: at),
      );
      await (db.update(
        db.bookingSeatTable,
      )..where((x) => x.personId.equals(p.id))).write(
        BookingSeatTableCompanion(personId: Value(same), updatedAt: at),
      );
      await (db.update(db.tripCheckTable)
            ..where((x) => x.personId.equals(p.id)))
          .write(TripCheckTableCompanion(personId: Value(same), updatedAt: at));
      // How a bill was split names people by id too.
      for (final e in gone.expenses) {
        final row = await (db.select(
          db.tripExpenseTable,
        )..where((x) => x.id.equals(e.id))).getSingle();
        if (row.detail?.contains(p.id) ?? false) {
          await (db.update(
            db.tripExpenseTable,
          )..where((x) => x.id.equals(e.id))).write(
            TripExpenseTableCompanion(
              detail: Value(row.detail!.replaceAll(p.id, same)),
            ),
          );
        }
      }
    }

    await (db.update(db.tripExpenseTable)..where((x) => x.tripId.equals(from)))
        .write(TripExpenseTableCompanion(tripId: into, updatedAt: at));
    await (db.update(db.visitTable)..where((x) => x.tripId.equals(from))).write(
      VisitTableCompanion(tripId: into, updatedAt: at),
    );
    await (db.update(db.bookingTable)..where((x) => x.tripId.equals(from)))
        .write(BookingTableCompanion(tripId: into, updatedAt: at));
    await (db.update(db.tripStopTable)..where((x) => x.tripId.equals(from)))
        .write(TripStopTableCompanion(tripId: into, updatedAt: at));
    await (db.update(db.tripPointTable)..where((x) => x.tripId.equals(from)))
        .write(TripPointTableCompanion(tripId: into, updatedAt: at));

    // A line written about the same day on both keeps both.
    final lines = {for (final d in await travel.dayLines(to)) d.day: d};
    for (final d in await travel.dayLines(from)) {
      final same = lines[d.day];
      if (same != null) {
        await (db.update(
          db.tripDayTable,
        )..where((x) => x.id.equals(same.id))).write(
          TripDayTableCompanion(
            line: Value('${same.line} ${d.line}'),
            updatedAt: at,
          ),
        );
      }
      await (db.update(db.tripDayTable)..where((x) => x.id.equals(d.id))).write(
        same == null
            ? TripDayTableCompanion(tripId: into, updatedAt: at)
            : TripDayTableCompanion(deletedAt: away, updatedAt: at),
      );
    }

    await _plans(to, from, now);
    await checks.joinLists(to, from, keep.trip.startDay!);

    await (db.update(db.tripTable)..where((x) => x.id.equals(from))).write(
      TripTableCompanion(deletedAt: away, updatedAt: at),
    );
  }

  /// One plan for both: the first one's way, with the weather and sights of
  /// the second beside its own.
  Future<void> _plans(String to, String from, DateTime now) async {
    Future<TripPlanRow?> of(String id) => (db.select(
      db.tripPlanTable,
    )..where((p) => p.id.equals(id) & p.deletedAt.isNull())).getSingleOrNull();
    final mine = await of(to), other = await of(from);
    if (other == null) return;
    if (mine == null) {
      await (db.delete(db.tripPlanTable)..where((p) => p.id.equals(to))).go();
      await db
          .into(db.tripPlanTable)
          .insert(other.copyWith(id: to, updatedAt: now));
    } else {
      TripFacts read(String? s) => s == null
          ? const TripFacts()
          : TripFacts.fromJson(jsonDecode(s) as Map<String, dynamic>);
      final a = read(mine.facts), b = read(other.facts);
      final names = {for (final p in a.places) p.name};
      await (db.update(db.tripPlanTable)..where((p) => p.id.equals(to))).write(
        TripPlanTableCompanion(
          facts: Value(
            jsonEncode(
              a
                  .copyWith(
                    weather: [
                      ...a.weather,
                      for (final w in b.weather)
                        if (a.on(w.day) == null) w,
                    ]..sort((x, y) => x.day.compareTo(y.day)),
                    places: [
                      ...a.places,
                      for (final p in b.places)
                        if (!names.contains(p.name)) p,
                    ],
                  )
                  .toJson(),
            ),
          ),
          ownStay: Value(mine.ownStay && other.ownStay),
          updatedAt: Value(now),
        ),
      );
    }
    await (db.update(db.tripPlanTable)..where((p) => p.id.equals(from))).write(
      TripPlanTableCompanion(deletedAt: Value(now), updatedAt: Value(now)),
    );
  }

  Future<List<int>> _rings(List<String> trips) async => [
    for (final c in await (db.select(
      db.tripCheckTable,
    )..where((x) => x.tripId.isIn(trips) & x.deletedAt.isNull())).get())
      ?c.reminderId,
  ];

  /// Every row the join may touch, each ready to be put back.
  Future<List<Future<void> Function()>> _snapshot(List<String> trips) async {
    final out = <Future<void> Function()>[];
    Future<List<R>> keep<T extends Table, R extends Insertable<R>>(
      TableInfo<T, R> table,
      Expression<bool> Function(T) which,
    ) async {
      final rows = await (db.select(table)..where(which)).get();
      for (final r in rows) {
        // Writes the empty fields too, so "deleted" is taken back.
        out.add(() => db.update(table).replace(r));
      }
      return rows;
    }

    await keep(db.tripTable, (t) => t.id.isIn(trips));
    await keep(db.tripPersonTable, (t) => t.tripId.isIn(trips));
    final bills = await keep(db.tripExpenseTable, (t) => t.tripId.isIn(trips));
    await keep(
      db.tripShareTable,
      (t) => t.expenseId.isIn([for (final b in bills) b.id]),
    );
    final visits = await keep(db.visitTable, (t) => t.tripId.isIn(trips));
    await keep(
      db.visitPersonTable,
      (t) => t.visitId.isIn([for (final v in visits) v.id]),
    );
    final booked = await keep(db.bookingTable, (t) => t.tripId.isIn(trips));
    await keep(
      db.bookingSeatTable,
      (t) => t.bookingId.isIn([for (final b in booked) b.id]),
    );
    await keep(db.tripStopTable, (t) => t.tripId.isIn(trips));
    await keep(db.tripPointTable, (t) => t.tripId.isIn(trips));
    final plans = await keep(db.tripPlanTable, (t) => t.id.isIn(trips));
    for (final id in trips) {
      if (plans.every((p) => p.id != id)) {
        // It had no plan of its own, so it goes back to none.
        out.add(
          () => (db.delete(
            db.tripPlanTable,
          )..where((p) => p.id.equals(id))).go().then((_) {}),
        );
      }
    }
    await keep(db.tripDayTable, (t) => t.tripId.isIn(trips));
    // Reminders first: a list row points at its own.
    for (final id in await _rings(trips)) {
      final r = await db.reminderDao.getReminderById(id);
      if (r == null) continue;
      out.add(
        () => db
            .into(db.reminderTable)
            .insertOnConflictUpdate(r.copyWith(alertSyncPending: true)),
      );
    }
    final lists = await (db.select(
      db.tripCheckTable,
    )..where((t) => t.tripId.isIn(trips))).get();
    out.add(() async {
      await (db.delete(
        db.tripCheckTable,
      )..where((t) => t.tripId.isIn(trips))).go();
      for (final r in lists) {
        await db.into(db.tripCheckTable).insertOnConflictUpdate(r);
      }
    });
    return out;
  }
}

final tripJoinProvider = Provider<TripJoin>(
  (ref) => TripJoin(ref.watch(databaseProvider)),
);
