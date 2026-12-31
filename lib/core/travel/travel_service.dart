import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../finance/fin_merchants.dart';
import '../utils/uuid.dart';
import 'travel_split.dart';

/// Where you are, from one GPS reading.
class LocationFix {
  const LocationFix(this.lat, this.lon);
  final double lat, lon;
}

/// A place the phone's map service suggests for a location.
class PlaceGuess {
  const PlaceGuess(this.name, {this.area, this.kind});
  final String name;
  final String? area;
  final String? kind;
}

/// One payment that evens up a trip: [from] pays [to] [amount].
class Settlement {
  const Settlement(this.from, this.to, this.amount);
  final String from, to;
  final double amount;
  @override
  String toString() => '$from→$to ${amount.toStringAsFixed(2)}';
}

double _round2(double v) => (v * 100).roundToDouble() / 100;

/// Net balance per person: positive = owed money, negative = owes.
Map<String, double> tripBalances(
  List<TripExpenseRow> expenses,
  List<TripShareRow> shares,
) {
  final net = <String, double>{};
  final live = {
    for (final e in expenses)
      if (e.deletedAt == null) e.id: e,
  };
  for (final e in live.values) {
    if (e.paidBy != null) net[e.paidBy!] = (net[e.paidBy!] ?? 0) + e.amount;
  }
  for (final s in shares) {
    if (s.deletedAt != null || !live.containsKey(s.expenseId)) continue;
    net[s.personId] = (net[s.personId] ?? 0) - s.amount;
  }
  return {for (final e in net.entries) e.key: _round2(e.value)};
}

/// The fewest payments that make everyone even (largest debtor pays the
/// largest creditor first). Amounts under one paisa are ignored.
List<Settlement> settleUp(Map<String, double> balances) {
  final creditors = [
    for (final e in balances.entries)
      if (e.value > 0.009) MapEntry(e.key, e.value),
  ]..sort((a, b) => b.value.compareTo(a.value));
  final debtors = [
    for (final e in balances.entries)
      if (e.value < -0.009) MapEntry(e.key, -e.value),
  ]..sort((a, b) => b.value.compareTo(a.value));
  final c = [
    for (final e in creditors) [e.key, e.value],
  ];
  final d = [
    for (final e in debtors) [e.key, e.value],
  ];
  final out = <Settlement>[];
  var i = 0, j = 0;
  while (i < d.length && j < c.length) {
    final pay = (d[i][1] as double) < (c[j][1] as double)
        ? d[i][1] as double
        : c[j][1] as double;
    out.add(Settlement(d[i][0] as String, c[j][0] as String, _round2(pay)));
    d[i][1] = (d[i][1] as double) - pay;
    c[j][1] = (c[j][1] as double) - pay;
    if ((d[i][1] as double) < 0.009) i++;
    if ((c[j][1] as double) < 0.009) j++;
  }
  return out;
}

/// Splits [amount] equally; leftover paise go to the first people so the
/// parts always add up exactly.
List<double> splitEqually(double amount, int people) {
  if (people <= 0) return const [];
  final paise = (amount * 100).round();
  final base = paise ~/ people;
  final extra = paise - base * people;
  return [for (var i = 0; i < people; i++) (base + (i < extra ? 1 : 0)) / 100];
}

/// Guesses what kind of place a name is, for its icon and the bill prompt.
String? guessPlaceKind(String name) {
  final n = name.toLowerCase();
  bool any(List<String> w) => w.any(n.contains);
  if (any([
    'restaurant',
    'cafe',
    'café',
    'coffee',
    'dhaba',
    'bar',
    'pub',
    'bistro',
    'kitchen',
    'bakery',
    'food',
    'pizza',
    'biryani',
    'shack',
    'diner',
  ])) {
    return 'food';
  }
  if (any(['beach', 'lake', 'falls', 'river', 'park', 'garden', 'hill'])) {
    return 'nature';
  }
  if (any(['hotel', 'resort', 'hostel', 'inn', 'homestay', 'villa'])) {
    return 'stay';
  }
  if (any(['fort', 'temple', 'church', 'museum', 'palace', 'mosque'])) {
    return 'sight';
  }
  if (any(['mall', 'market', 'store', 'shop', 'bazaar'])) return 'shop';
  if (any(['airport', 'station', 'terminal', 'bus stand'])) return 'transit';
  return null;
}

/// A trip with its people, visits and money, ready for the screens.
class TripView {
  const TripView({
    required this.trip,
    required this.people,
    required this.visits,
    required this.expenses,
    required this.shares,
    this.attendance = const [],
  });
  final TripRow trip;
  final List<TripPersonRow> people;
  final List<VisitRow> visits;
  final List<TripExpenseRow> expenses;
  final List<TripShareRow> shares;

  /// Who was at which place.
  final List<VisitPersonRow> attendance;

  /// The people at [visitId]; everyone when nobody was picked.
  List<TripPersonRow> peopleAt(String visitId) {
    final ids = {
      for (final a in attendance)
        if (a.visitId == visitId) a.personId,
    };
    return ids.isEmpty
        ? people
        : people.where((p) => ids.contains(p.id)).toList();
  }

  /// Nights in the trip (days minus one), or null without both dates.
  int? get nights {
    final s = trip.startDay, e = trip.endDay;
    if (s == null || e == null) return null;
    final n = DateTime.utc(
      e.year,
      e.month,
      e.day,
    ).difference(DateTime.utc(s.year, s.month, s.day)).inDays;
    return n < 1 ? 1 : n;
  }

  /// People as the split math sees them.
  List<SplitPerson> splitPeople(Iterable<TripPersonRow> who) => [
    for (final p in who)
      SplitPerson(
        p.id,
        diet: Diet.from(p.diet),
        drinks: p.drinks,
        nights: p.nights,
      ),
  ];

  /// Real spending per category (uncategorised bills count as other).
  Map<BillCategory, double> get byCategory {
    final out = <BillCategory, double>{};
    for (final e in expenses) {
      if (e.kind != 'expense') continue;
      final c = BillCategory.from(e.category) ?? BillCategory.other;
      out[c] = (out[c] ?? 0) + e.amount;
    }
    return out;
  }

  /// What one person paid on the trip (pay-backs excluded).
  double paidBy(String personId) => expenses
      .where((e) => e.kind == 'expense' && e.paidBy == personId)
      .fold(0, (s, e) => s + e.amount);

  /// One person's share of the real spending.
  double shareOf(String personId) {
    final ids = {
      for (final e in expenses)
        if (e.kind == 'expense') e.id,
    };
    return shares
        .where((s) => s.personId == personId && ids.contains(s.expenseId))
        .fold(0, (sum, s) => sum + s.amount);
  }

  bool get ended => trip.endedAt != null;

  String get id => trip.id;
  TripPersonRow? get me => people.where((p) => p.isMe).firstOrNull;
  String nameOf(String? personId) => personId == null
      ? 'Someone'
      : people.where((p) => p.id == personId).firstOrNull?.name ?? 'Someone';

  /// Real spending (pay-backs excluded).
  double get total => expenses
      .where((e) => e.kind == 'expense')
      .fold(0, (sum, e) => sum + e.amount);

  /// Your part of the real spending.
  double get myShare {
    final ids = {
      for (final e in expenses)
        if (e.kind == 'expense') e.id,
    };
    return shares
        .where((s) => s.personId == me?.id && ids.contains(s.expenseId))
        .fold(0, (sum, s) => sum + s.amount);
  }

  Map<String, double> get balances => tripBalances(expenses, shares);
  List<Settlement> get settlements => settleUp(balances);

  /// What you owe (positive) or are owed (negative), net.
  double get myNet => -(balances[me?.id] ?? 0);

  /// True between the start and end day (inclusive), or from the start day
  /// on for a trip with no end.
  bool isLive(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final s = trip.startDay;
    final e = trip.endDay;
    if (s == null || trip.endedAt != null) return false;
    if (today.isBefore(s)) return false;
    return e == null || !today.isAfter(e);
  }

  /// "Day 2 of 4", "Day 3", or null when the trip isn't on.
  String? dayLabel(DateTime now) {
    if (!isLive(now)) return null;
    final today = DateTime.utc(now.year, now.month, now.day);
    final s = trip.startDay!;
    final day = today.difference(DateTime.utc(s.year, s.month, s.day)).inDays;
    final e = trip.endDay;
    if (e == null) return 'Day ${day + 1}';
    final len =
        DateTime.utc(
          e.year,
          e.month,
          e.day,
        ).difference(DateTime.utc(s.year, s.month, s.day)).inDays +
        1;
    return 'Day ${day + 1} of $len';
  }
}

/// A visit Home should ask about: add the bill, photos or a note.
class VisitPrompt {
  const VisitPrompt(this.visit, {required this.hasBill, required this.photos});
  final VisitRow visit;
  final bool hasBill;
  final int photos;
}

/// The one write path for Travel (docs/PRODUCT.md §7).
class TravelService {
  TravelService(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() clock;

  static DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

  // ── Reads ──────────────────────────────────────────────────────────────

  /// Re-emits whenever any travel table changes.
  Stream<void> changes() => db
      .customSelect(
        // A unique statement: drift shares streams by SQL text alone, so a
        // plain 'SELECT 1' here would merge with other features' change
        // streams and miss this feature's writes.
        'SELECT 1 AS travel_changes',
        readsFrom: {
          db.tripTable,
          db.tripPersonTable,
          db.visitTable,
          db.tripExpenseTable,
          db.tripShareTable,
          db.visitPhotoTable,
          db.tripDayTable,
        },
      )
      .watch()
      .map((_) {});

  /// Every trip with its people, visits and money, in five queries however
  /// many trips there are.
  Future<List<TripView>> trips() async {
    final rows =
        await (db.select(db.tripTable)
              ..where((t) => t.deletedAt.isNull())
              ..orderBy([(t) => OrderingTerm.desc(t.startDay)]))
            .get();
    return _views(rows);
  }

  Future<TripView?> trip(String id) async {
    final t = await (db.select(
      db.tripTable,
    )..where((r) => r.id.equals(id) & r.deletedAt.isNull())).getSingleOrNull();
    return t == null ? null : (await _views([t])).single;
  }

  Future<List<TripView>> _views(List<TripRow> rows) async {
    if (rows.isEmpty) return const [];
    final ids = rows.map((t) => t.id).toList();
    final people =
        await (db.select(db.tripPersonTable)
              ..where((p) => p.tripId.isIn(ids) & p.deletedAt.isNull())
              ..orderBy([
                (p) => OrderingTerm.desc(p.isMe),
                (p) => OrderingTerm.asc(p.createdAt),
              ]))
            .get();
    final visits =
        await (db.select(db.visitTable)
              ..where((v) => v.tripId.isIn(ids) & v.deletedAt.isNull())
              ..orderBy([(v) => OrderingTerm.asc(v.at)]))
            .get();
    final expenses =
        await (db.select(db.tripExpenseTable)
              ..where((e) => e.tripId.isIn(ids) & e.deletedAt.isNull())
              ..orderBy([(e) => OrderingTerm.desc(e.at)]))
            .get();
    final expenseIds = expenses.map((e) => e.id).toList();
    final shares = expenseIds.isEmpty
        ? <TripShareRow>[]
        : await (db.select(db.tripShareTable)..where(
                (s) => s.expenseId.isIn(expenseIds) & s.deletedAt.isNull(),
              ))
              .get();
    final visitIds = visits.map((v) => v.id).toList();
    final attendance = visitIds.isEmpty
        ? <VisitPersonRow>[]
        : await (db.select(db.visitPersonTable)
                ..where((a) => a.visitId.isIn(visitIds) & a.deletedAt.isNull()))
              .get();
    final expenseTrip = {for (final e in expenses) e.id: e.tripId};
    final visitTrip = {for (final v in visits) v.id: v.tripId};
    return [
      for (final t in rows)
        TripView(
          trip: t,
          people: people.where((p) => p.tripId == t.id).toList(),
          visits: visits.where((v) => v.tripId == t.id).toList(),
          expenses: expenses.where((e) => e.tripId == t.id).toList(),
          shares: shares
              .where((s) => expenseTrip[s.expenseId] == t.id)
              .toList(),
          attendance: attendance
              .where((a) => visitTrip[a.visitId] == t.id)
              .toList(),
        ),
    ];
  }

  /// The trip happening now, if any.
  Future<TripView?> liveTrip() async {
    final now = clock();
    for (final t in await trips()) {
      if (t.isLive(now)) return t;
    }
    return null;
  }

  /// Every visit, newest first.
  Future<List<VisitRow>> visits({int? limit}) {
    final q = db.select(db.visitTable)
      ..where((v) => v.deletedAt.isNull())
      ..orderBy([(v) => OrderingTerm.desc(v.at)]);
    if (limit != null) q.limit(limit);
    return q.get();
  }

  Future<VisitRow?> visit(String id) => (db.select(
    db.visitTable,
  )..where((v) => v.id.equals(id) & v.deletedAt.isNull())).getSingleOrNull();

  Future<List<VisitPhotoRow>> photos({String? visitId, String? tripId}) async {
    final q = db.select(db.visitPhotoTable)
      ..where((p) => p.deletedAt.isNull())
      ..orderBy([(p) => OrderingTerm.asc(p.createdAt)]);
    final all = await q.get();
    if (visitId != null) return all.where((p) => p.visitId == visitId).toList();
    if (tripId != null) {
      final ids = (await (db.select(
        db.visitTable,
      )..where((v) => v.tripId.equals(tripId))).get()).map((v) => v.id).toSet();
      return all.where((p) => ids.contains(p.visitId)).toList();
    }
    return all;
  }

  /// Bills attached to a visit (trip or personal).
  Future<List<TripExpenseRow>> billsFor(String visitId) => (db.select(
    db.tripExpenseTable,
  )..where((e) => e.visitId.equals(visitId) & e.deletedAt.isNull())).get();

  /// Visits from the last 3 days that Home should ask about, newest first.
  Future<List<VisitPrompt>> prompts() async {
    final since = clock().subtract(const Duration(days: 3));
    final recent =
        await (db.select(db.visitTable)
              ..where(
                (v) =>
                    v.deletedAt.isNull() &
                    v.settled.equals(false) &
                    v.at.isBiggerOrEqualValue(since),
              )
              ..orderBy([(v) => OrderingTerm.desc(v.at)]))
            .get();
    final out = <VisitPrompt>[];
    for (final v in recent) {
      final bills = await billsFor(v.id);
      final photos = await this.photos(visitId: v.id);
      if (bills.isNotEmpty && photos.isNotEmpty) continue;
      out.add(VisitPrompt(v, hasBill: bills.isNotEmpty, photos: photos.length));
    }
    return out;
  }

  // ── Trips and people ───────────────────────────────────────────────────

  /// Makes a trip. Only [name] is needed; you are added automatically.
  Future<String> createTrip({
    required String name,
    DateTime? start,
    DateTime? end,
    List<String> people = const [],
    List<PersonDraft> party = const [],
    PersonDraft? me,
    double? budget,
  }) async {
    final n = _clean(name, 'Give the trip a name.');
    if (start != null && end != null && end.isBefore(start)) {
      throw ArgumentError('The trip ends before it starts.');
    }
    if (budget != null &&
        (!budget.isFinite || budget <= 0 || budget > 100000000)) {
      throw ArgumentError('Budget must be between 1 and 100,000,000.');
    }
    final now = clock();
    final id = newUuid();
    await db.transaction(() async {
      await db
          .into(db.tripTable)
          .insert(
            TripTableCompanion.insert(
              id: id,
              name: n,
              startDay: Value(start == null ? null : _day(start)),
              endDay: Value(end == null ? null : _day(end)),
              budget: Value(budget != null && budget > 0 ? budget : null),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _insertPerson(
        id,
        'You',
        isMe: true,
        diet: me?.diet,
        drinks: me?.drinks ?? false,
      );
      for (final p in people) {
        if (p.trim().isNotEmpty) await _insertPerson(id, p);
      }
      for (final p in party) {
        if (p.name.trim().isNotEmpty) {
          await _insertPerson(id, p.name, diet: p.diet, drinks: p.drinks);
        }
      }
    });
    return id;
  }

  Future<void> editTrip(
    String id, {
    String? name,
    Value<DateTime?> start = const Value.absent(),
    Value<DateTime?> end = const Value.absent(),
    Value<double?> budget = const Value.absent(),
  }) async {
    final cur = await (db.select(
      db.tripTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (cur == null) return;
    final nextStart = start.present
        ? (start.value == null ? null : _day(start.value!))
        : cur.startDay;
    final nextEnd = end.present
        ? (end.value == null ? null : _day(end.value!))
        : cur.endDay;
    if (nextStart != null && nextEnd != null && nextEnd.isBefore(nextStart)) {
      throw ArgumentError('The trip ends before it starts.');
    }
    await (db.update(db.tripTable)..where((t) => t.id.equals(id))).write(
      TripTableCompanion(
        budget: budget,
        name: name == null
            ? const Value.absent()
            : Value(_clean(name, 'Give the trip a name.')),
        startDay: start.present ? Value(nextStart) : const Value.absent(),
        endDay: end.present ? Value(nextEnd) : const Value.absent(),
        updatedAt: Value(clock()),
      ),
    );
  }

  /// Soft-deletes a trip. Its visits stay as everyday visits; its bills go.
  Future<DateTime> deleteTrip(String id) async {
    final now = clock();
    await db.transaction(() async {
      await (db.update(db.tripTable)..where((t) => t.id.equals(id))).write(
        TripTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      // Soft-delete bills' shares too so no orphan rows remain.
      final expenses = await (db.select(
        db.tripExpenseTable,
      )..where((e) => e.tripId.equals(id) & e.deletedAt.isNull())).get();
      if (expenses.isNotEmpty) {
        final expIds = expenses.map((e) => e.id).toList();
        await (db.update(
          db.tripShareTable,
        )..where((s) => s.expenseId.isIn(expIds) & s.deletedAt.isNull())).write(
          TripShareTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
        );
      }
      await (db.update(
        db.tripExpenseTable,
      )..where((e) => e.tripId.equals(id) & e.deletedAt.isNull())).write(
        TripExpenseTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await (db.update(db.visitTable)..where((v) => v.tripId.equals(id))).write(
        VisitTableCompanion(tripId: const Value(null), updatedAt: Value(now)),
      );
      // Its bookings go too, with their reminders, seats and originals.
      final booked = await (db.select(
        db.bookingTable,
      )..where((b) => b.tripId.equals(id) & b.deletedAt.isNull())).get();
      for (final b in booked) {
        if (b.reminderId != null) {
          await db.reminderDao.deleteReminder(b.reminderId!);
        }
        await (db.update(
          db.bookingSeatTable,
        )..where((s) => s.bookingId.equals(b.id) & s.deletedAt.isNull())).write(
          BookingSeatTableCompanion(
            updatedAt: Value(now),
            deletedAt: Value(now),
          ),
        );
        await (db.update(
          db.bookingFileTable,
        )..where((f) => f.bookingId.equals(b.id) & f.deletedAt.isNull())).write(
          BookingFileTableCompanion(
            updatedAt: Value(now),
            deletedAt: Value(now),
          ),
        );
      }
      await (db.update(
        db.tripPersonTable,
      )..where((p) => p.tripId.equals(id) & p.deletedAt.isNull())).write(
        TripPersonTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await (db.update(
        db.bookingTable,
      )..where((b) => b.tripId.equals(id) & b.deletedAt.isNull())).write(
        BookingTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await (db.update(
        db.tripStopTable,
      )..where((x) => x.tripId.equals(id) & x.deletedAt.isNull())).write(
        TripStopTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await (db.update(
        db.tripPlanTable,
      )..where((x) => x.id.equals(id) & x.deletedAt.isNull())).write(
        TripPlanTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await (db.update(
        db.tripDayTable,
      )..where((x) => x.tripId.equals(id) & x.deletedAt.isNull())).write(
        TripDayTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      // Where you were goes for good, a day after the trip itself, so Undo
      // can still bring it back.
      await (db.delete(db.tripPointTable)..where(
            (x) => x.deletedAt.isSmallerThanValue(
              now.subtract(const Duration(days: 1)),
            ),
          ))
          .go();
      await (db.update(
        db.tripPointTable,
      )..where((x) => x.tripId.equals(id) & x.deletedAt.isNull())).write(
        TripPointTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      final checks = await (db.select(
        db.tripCheckTable,
      )..where((x) => x.tripId.equals(id) & x.deletedAt.isNull())).get();
      for (final c in checks) {
        if (c.reminderId != null) {
          await db.reminderDao.deleteReminder(c.reminderId!);
        }
      }
      await (db.update(
        db.tripCheckTable,
      )..where((x) => x.tripId.equals(id) & x.deletedAt.isNull())).write(
        TripCheckTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await moneyInStep(trip: id);
    });
    return now;
  }

  Future<String> addPerson(
    String tripId,
    String name, {
    Diet? diet,
    bool drinks = false,
  }) => _insertPerson(tripId, name, diet: diet, drinks: drinks);

  /// Changes a person's name, food, drinks or nights.
  Future<void> editPerson(
    String id, {
    String? name,
    Value<Diet?> diet = const Value.absent(),
    bool? drinks,
    Value<int?> nights = const Value.absent(),
    Value<String?> upi = const Value.absent(),
  }) => (db.update(db.tripPersonTable)..where((p) => p.id.equals(id))).write(
    TripPersonTableCompanion(
      name: name == null
          ? const Value.absent()
          : Value(_clean(name, 'Add a name.')),
      diet: diet.present ? Value(diet.value?.name) : const Value.absent(),
      drinks: drinks == null ? const Value.absent() : Value(drinks),
      nights: nights,
      upi: upi,
      updatedAt: Value(clock()),
    ),
  );

  /// Medicine doses due on the trip's days: how many were taken, of how many.
  Future<(int, int)> doses(TripRow t) async {
    final from = t.startDay, to = t.endDay ?? t.startDay;
    if (from == null || to == null) return (0, 0);
    String day(DateTime d) =>
        '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
    final rows = await (db.select(
      db.medicineLogTable,
    )..where((l) => l.dateStr.isBetweenValues(day(from), day(to)))).get();
    return (rows.where((l) => l.isTaken).length, rows.length);
  }

  /// Ends a trip: it stops being live and its summary is ready.
  Future<void> endTrip(String id) async {
    final now = clock();
    final t = await (db.select(
      db.tripTable,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    if (t == null) return;
    final today = _day(now);
    final safeEnd = t.startDay != null && today.isBefore(t.startDay!)
        ? t.startDay!
        : today;
    await (db.update(db.tripTable)..where((r) => r.id.equals(id))).write(
      TripTableCompanion(
        endedAt: Value(now),
        endDay: t.endDay == null || t.endDay!.isAfter(safeEnd)
            ? Value(safeEnd)
            : const Value.absent(),
        updatedAt: Value(now),
      ),
    );
  }

  Future<String> _insertPerson(
    String tripId,
    String name, {
    bool isMe = false,
    Diet? diet,
    bool drinks = false,
  }) async {
    final now = clock();
    final id = newUuid();
    await db
        .into(db.tripPersonTable)
        .insert(
          TripPersonTableCompanion.insert(
            id: id,
            tripId: tripId,
            name: _clean(name, 'Add a name.'),
            isMe: Value(isMe),
            diet: Value(diet?.name),
            drinks: Value(drinks),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  /// Removes a person who isn't in any bill yet.
  Future<void> removePerson(String personId) async {
    final paid = await (db.select(
      db.tripExpenseTable,
    )..where((e) => e.paidBy.equals(personId) & e.deletedAt.isNull())).get();
    final shared = await (db.select(
      db.tripShareTable,
    )..where((s) => s.personId.equals(personId) & s.deletedAt.isNull())).get();
    if (paid.isNotEmpty || shared.isNotEmpty) {
      throw ArgumentError('They are part of a bill. Remove those bills first.');
    }
    final now = clock();
    await (db.update(
      db.tripPersonTable,
    )..where((p) => p.id.equals(personId))).write(
      TripPersonTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
    );
  }

  // ── Visits ─────────────────────────────────────────────────────────────

  /// Saves a visit. [tripId] defaults to the live trip.
  Future<String> addVisit({
    required String name,
    String? area,
    LocationFix? fix,
    DateTime? at,
    String? kind,
    String? weather,
    bool named = true,
    Value<String?> tripId = const Value.absent(),
  }) async {
    final now = clock();
    final id = newUuid();
    final trip = tripId.present ? tripId.value : (await liveTrip())?.id;
    await db
        .into(db.visitTable)
        .insert(
          VisitTableCompanion.insert(
            id: id,
            tripId: Value(trip),
            name: _clean(name, 'Name this place.'),
            area: Value(area),
            lat: Value(fix?.lat),
            lon: Value(fix?.lon),
            at: at ?? now,
            kind: Value(kind ?? guessPlaceKind(name)),
            weather: Value(weather),
            named: Value(named),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  Future<void> editVisit(
    String id, {
    String? name,
    Value<String?> area = const Value.absent(),
    Value<String?> note = const Value.absent(),
    Value<int?> rating = const Value.absent(),
    Value<String?> tripId = const Value.absent(),
    Value<String?> kind = const Value.absent(),
    Value<String?> weather = const Value.absent(),
    LocationFix? fix,
  }) async {
    // A new name with no kind yet picks one ("Baga Beach" is nature).
    if (name != null && !kind.present) {
      final current = await visit(id);
      if (current != null && current.kind == null) {
        final guess = guessPlaceKind(name);
        if (guess != null) kind = Value(guess);
      }
    }
    await (db.update(db.visitTable)..where((v) => v.id.equals(id))).write(
      VisitTableCompanion(
        weather: weather,
        lat: fix == null ? const Value.absent() : Value(fix.lat),
        lon: fix == null ? const Value.absent() : Value(fix.lon),
        name: name == null
            ? const Value.absent()
            : Value(_clean(name, 'Name this place.')),
        named: name == null ? const Value.absent() : const Value(true),
        area: area,
        note: note,
        rating: rating,
        tripId: tripId,
        kind: kind,
        updatedAt: Value(clock()),
      ),
    );
  }

  /// Home stops asking about this visit.
  Future<void> settleVisit(String id, {bool settled = true}) =>
      (db.update(db.visitTable)..where((v) => v.id.equals(id))).write(
        VisitTableCompanion(settled: Value(settled), updatedAt: Value(clock())),
      );

  /// Soft-deletes a visit with its bills and photos (Undo: [restoreVisit]).
  Future<DateTime> deleteVisit(String id) async {
    final now = clock();
    final gone = VisitTableCompanion(
      updatedAt: Value(now),
      deletedAt: Value(now),
    );
    await db.transaction(() async {
      await (db.update(
        db.visitTable,
      )..where((v) => v.id.equals(id))).write(gone);
      await (db.update(
        db.tripExpenseTable,
      )..where((e) => e.visitId.equals(id) & e.deletedAt.isNull())).write(
        TripExpenseTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await (db.update(
        db.visitPhotoTable,
      )..where((p) => p.visitId.equals(id) & p.deletedAt.isNull())).write(
        VisitPhotoTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await moneyInStep(visit: id);
    });
    return now;
  }

  Future<void> restoreVisit(String id, DateTime deletedAt) async {
    final now = clock();
    await db.transaction(() async {
      await (db.update(db.visitTable)..where((v) => v.id.equals(id))).write(
        VisitTableCompanion(
          updatedAt: Value(now),
          deletedAt: const Value(null),
        ),
      );
      await (db.update(
            db.tripExpenseTable,
          )..where((e) => e.visitId.equals(id) & e.deletedAt.equals(deletedAt)))
          .write(
            TripExpenseTableCompanion(
              updatedAt: Value(now),
              deletedAt: const Value(null),
            ),
          );
      await (db.update(
            db.visitPhotoTable,
          )..where((p) => p.visitId.equals(id) & p.deletedAt.equals(deletedAt)))
          .write(
            VisitPhotoTableCompanion(
              updatedAt: Value(now),
              deletedAt: const Value(null),
            ),
          );
      await moneyInStep(visit: id);
    });
  }

  /// Who was at a place. An empty list means everyone on the trip.
  Future<void> setVisitPeople(
    String visitId,
    Iterable<String> personIds,
  ) async {
    final now = clock();
    await db.transaction(() async {
      await (db.update(
        db.visitPersonTable,
      )..where((a) => a.visitId.equals(visitId) & a.deletedAt.isNull())).write(
        VisitPersonTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      for (final p in personIds.toSet()) {
        await db
            .into(db.visitPersonTable)
            .insert(
              VisitPersonTableCompanion.insert(
                id: newUuid(),
                visitId: visitId,
                personId: p,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
    });
  }

  /// Fills in a place saved instantly ("I'm here") once the phone knows
  /// where it is. Leaves a name the user already typed alone.
  Future<void> nameVisit(
    String id, {
    required LocationFix? fix,
    required List<PlaceGuess> guesses,
    String? weather,
  }) async {
    final v = await visit(id);
    if (v == null) return;
    final best = guesses.firstOrNull;
    await (db.update(db.visitTable)..where((r) => r.id.equals(id))).write(
      VisitTableCompanion(
        lat: fix == null ? const Value.absent() : Value(fix.lat),
        lon: fix == null ? const Value.absent() : Value(fix.lon),
        weather: weather == null ? const Value.absent() : Value(weather),
        name: v.named || best == null
            ? const Value.absent()
            : Value(_clean(best.name, 'Name this place.')),
        area: v.named || best == null ? const Value.absent() : Value(best.area),
        kind: v.named || best == null
            ? const Value.absent()
            : Value(best.kind ?? guessPlaceKind(best.name)),
        named: v.named || best == null
            ? const Value.absent()
            : const Value(true),
        updatedAt: Value(clock()),
      ),
    );
  }

  /// Names visits that were captured offline, once a name is available.
  Future<List<VisitRow>> unnamedVisits() => (db.select(
    db.visitTable,
  )..where((v) => v.named.equals(false) & v.deletedAt.isNull())).get();

  // ── Bills ──────────────────────────────────────────────────────────────

  /// Adds a bill, or changes the one called [id]. On a trip it is shared by
  /// [sharedWith] (default: the people at [visitId], else everyone) using
  /// [splitMode] (default: from the category and the group, see
  /// [defaultSplitMode]). Without a trip it is simply yours.
  Future<String> addBill({
    String? id,
    String? tripId,
    String? visitId,
    required String title,
    required double amount,
    String? paidBy,
    List<String>? sharedWith,
    DateTime? at,
    BillCategory? category,
    SplitMode? splitMode,
    double? vegPart,
    BillDetail detail = const BillDetail(),
    int? moneyId,
    double? myMoneyAmount,
  }) async {
    if (!amount.isFinite || amount <= 0 || amount > 100000000) {
      throw ArgumentError('Enter an amount above zero.');
    }
    final t = _clean(title, 'What was it for?');
    final now = clock();
    final bill = id ?? newUuid();
    final cat = category ?? guessBillCategory(t);
    final before = id == null ? null : await _billRow(id);
    final wasMine = before != null && await _mine(before);
    await db.transaction(() async {
      Map<String, double> parts = const {};
      String? payer = paidBy;
      SplitMode? mode;
      if (tripId != null) {
        final view = await trip(tripId);
        if (view == null) throw ArgumentError('This trip no longer exists.');
        final ids = view.people.map((p) => p.id).toSet();
        final defaults = visitId == null
            ? view.people.map((p) => p.id).toList()
            : view.peopleAt(visitId).map((p) => p.id).toList();
        final members = (sharedWith ?? defaults).where(ids.contains).toSet();
        if (members.isEmpty) {
          throw ArgumentError('Choose who shares this bill.');
        }
        payer ??= view.me?.id;
        if (payer == null || !ids.contains(payer)) {
          throw ArgumentError('Choose who paid.');
        }
        final who = [
          for (final p in view.splitPeople(
            view.people.where((p) => members.contains(p.id)),
          ))
            detail.of(p),
        ];
        mode = splitMode ?? defaultSplitMode(cat, who);
        parts = computeSplit(
          amount: amount,
          people: who,
          mode: mode,
          vegPart: vegPart,
          drinksPart: detail.drinksPart,
          dishes: detail.dishes,
          custom: detail.custom,
          tripNights: view.nights,
        );
      }
      final row = TripExpenseTableCompanion(
        tripId: Value(tripId),
        visitId: Value(visitId),
        title: Value(t),
        amount: Value(_round2(amount)),
        paidBy: Value(payer),
        category: Value(cat?.name),
        splitMode: Value(mode?.name),
        vegPart: Value(mode == SplitMode.diet ? vegPart : null),
        detail: Value(detail.isEmpty ? null : jsonEncode(detail.toJson())),
        moneyId: moneyId == null ? const Value.absent() : Value(moneyId),
        at: id != null && at == null ? const Value.absent() : Value(at ?? now),
        updatedAt: Value(now),
      );
      if (id == null) {
        await db
            .into(db.tripExpenseTable)
            .insert(row.copyWith(id: Value(bill), createdAt: Value(now)));
      } else {
        await (db.update(
          db.tripExpenseTable,
        )..where((e) => e.id.equals(id))).write(row);
        await (db.update(
          db.tripShareTable,
        )..where((x) => x.expenseId.equals(id) & x.deletedAt.isNull())).write(
          TripShareTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
        );
      }
      for (final e in parts.entries) {
        if (e.value <= 0) continue;
        await db
            .into(db.tripShareTable)
            .insert(
              TripShareTableCompanion.insert(
                id: newUuid(),
                expenseId: bill,
                personId: e.key,
                amount: e.value,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
      await _toMoney(bill, add: !wasMine, myMoneyAmount: myMoneyAmount);
    });
    return bill;
  }

  Future<void> deleteBill(String id, {bool undo = false}) async {
    final now = clock();
    await db.transaction(() async {
      await (db.update(
        db.tripExpenseTable,
      )..where((e) => e.id.equals(id))).write(
        TripExpenseTableCompanion(
          updatedAt: Value(now),
          deletedAt: Value(undo ? null : now),
        ),
      );
      await _toMoney(id, add: undo);
    });
  }

  // ── The same spending in Money ─────────────────────────────────────────

  Future<TripExpenseRow?> _billRow(String id) => (db.select(
    db.tripExpenseTable,
  )..where((e) => e.id.equals(id))).getSingleOrNull();

  /// Paid out of my pocket: a bill I paid, or one outside any trip.
  Future<bool> _mine(TripExpenseRow e) async {
    if (e.kind != 'expense') return false;
    if (e.tripId == null) return true;
    final who = await (db.select(
      db.tripPersonTable,
    )..where((p) => p.id.equals(e.paidBy ?? ''))).getSingleOrNull();
    return who?.isMe ?? false;
  }

  /// Keeps Money in step with one bill. What I paid is spending there, once:
  /// a payment Money already has (picked on the bill, or the same amount
  /// within a day) is linked, not added again. Only a payment written here is
  /// ever changed or removed, and never after the person edited it in Money
  /// or a bank message confirmed it.
  Future<void> _toMoney(
    String billId, {
    required bool add,
    double? myMoneyAmount,
  }) async {
    final e = await _billRow(billId);
    if (e == null) return;
    final money = db.financeTransactionTable;
    final uuid = 'trip:$billId';
    final own = await (db.select(
      money,
    )..where((m) => m.uuid.equals(uuid))).getSingleOrNull();
    if (e.deletedAt != null || !await _mine(e)) {
      if (own == null || own.userEdited) return;
      final seen =
          await (db.select(db.finExtractionTable)
                ..where((x) => x.transactionId.equals(own.id))
                ..limit(1))
              .get();
      if (seen.isEmpty) await db.financeDao.deleteTransaction(own.id);
      return;
    }

    // Never log someone else's half of a shared ticket/bill as YOUR spending.
    var moneyAmount = e.amount;
    if (myMoneyAmount != null) {
      moneyAmount = _round2(myMoneyAmount);
    } else if (e.tripId != null) {
      final meRow =
          await (db.select(db.tripPersonTable)..where(
                (p) =>
                    p.tripId.equals(e.tripId!) &
                    p.isMe.equals(true) &
                    p.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      final shares = await (db.select(
        db.tripShareTable,
      )..where((s) => s.expenseId.equals(billId) & s.deletedAt.isNull())).get();
      if (meRow != null && shares.length > 1) {
        final mine = shares.where((s) => s.personId == meRow.id).firstOrNull;
        moneyAmount = mine == null ? 0 : _round2(mine.amount);
      }
    }

    // If your personal share is ₹0 (e.g. booked entirely for someone else),
    // don't charge Money at all.
    if (moneyAmount <= 0) {
      if (own != null && !own.userEdited) {
        final seen =
            await (db.select(db.finExtractionTable)
                  ..where((x) => x.transactionId.equals(own.id))
                  ..limit(1))
                .get();
        if (seen.isEmpty) await db.financeDao.deleteTransaction(own.id);
      }
      return;
    }

    final trip = e.tripId == null
        ? null
        : await (db.select(
            db.tripTable,
          )..where((t) => t.id.equals(e.tripId!))).getSingleOrNull();
    final isSplit = (moneyAmount - e.amount).abs() > 0.5;
    final noteParts = [
      if (trip != null) '${trip.name} trip',
      if (isSplit)
        'Your share of ₹${e.amount.toStringAsFixed(e.amount % 1 == 0 ? 0 : 2)}',
    ];
    final row = FinanceTransactionTableCompanion(
      title: Value(e.title),
      amount: Value(moneyAmount),
      type: const Value('expense'),
      category: Value(switch (BillCategory.from(e.category)) {
        BillCategory.food || BillCategory.drinks => FinCategory.food,
        BillCategory.shopping => FinCategory.shopping,
        _ => FinCategory.travel,
      }),
      date: Value(e.at),
      notes: Value(noteParts.isEmpty ? null : noteParts.join(' · ')),
      uuid: Value(uuid),
    );
    if (own != null) {
      if (own.userEdited) return;
      await (db.update(money)..where((m) => m.id.equals(own.id))).write(
        FinanceDao.withEngineFields(row),
      );
      return;
    }
    if (!add) return;
    if (e.moneyId != null) {
      final linked = await (db.select(
        money,
      )..where((m) => m.id.equals(e.moneyId!))).getSingleOrNull();
      if (linked != null) return;
    }
    const day = Duration(days: 1);
    final near =
        await (db.select(money)..where(
              (m) =>
                  (m.kind.equals('purchase') |
                      (m.kind.isNull() & m.type.equals('expense'))) &
                  m.deletedAt.isNull() &
                  m.amount.isBetweenValues(
                    moneyAmount - .99,
                    moneyAmount + .99,
                  ) &
                  m.date.isBetweenValues(e.at.subtract(day), e.at.add(day)),
            ))
            .get();
    final taken = {
      for (final x
          in await (db.select(db.tripExpenseTable)..where(
                (x) =>
                    x.moneyId.isNotNull() &
                    x.deletedAt.isNull() &
                    x.id.equals(billId).not(),
              ))
              .get())
        x.moneyId,
    };
    final free = near.where((m) => !taken.contains(m.id)).firstOrNull;
    final id = free?.id ?? await db.financeDao.insertTransaction(row);
    await (db.update(db.tripExpenseTable)..where((x) => x.id.equals(billId)))
        .write(TripExpenseTableCompanion(moneyId: Value(id)));
  }

  /// After many bills went or came back together.
  Future<void> moneyInStep({String? trip, String? visit}) async {
    final rows =
        await (db.select(db.tripExpenseTable)..where(
              (e) => trip != null
                  ? e.tripId.equals(trip)
                  : e.visitId.equals(visit!),
            ))
            .get();
    for (final e in rows) {
      // Older bills that never reached Money stay out of it.
      await _toMoney(e.id, add: e.deletedAt == null && e.moneyId != null);
    }
  }

  /// Records one settle-up payment ([s.from] paid [s.to]). Returns its id
  /// (for Undo).
  Future<String> markPaid(String tripId, Settlement s) async {
    final view = await trip(tripId);
    final now = clock();
    final id = newUuid();
    await db.transaction(() async {
      await db
          .into(db.tripExpenseTable)
          .insert(
            TripExpenseTableCompanion.insert(
              id: id,
              tripId: Value(tripId),
              title:
                  '${view?.nameOf(s.from) ?? 'Someone'} paid '
                  '${view?.nameOf(s.to) ?? 'someone'}',
              amount: s.amount,
              paidBy: Value(s.from),
              kind: const Value('settlement'),
              at: now,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db
          .into(db.tripShareTable)
          .insert(
            TripShareTableCompanion.insert(
              id: newUuid(),
              expenseId: id,
              personId: s.to,
              amount: s.amount,
              createdAt: now,
              updatedAt: now,
            ),
          );
    });
    return id;
  }

  /// Records the settle-up payments so every balance returns to zero.
  /// Returns the ids of the pay-back rows (for Undo).
  Future<List<String>> markSettled(String tripId) async {
    final view = await trip(tripId);
    if (view == null) return const [];
    final ids = <String>[];
    final now = clock();
    await db.transaction(() async {
      for (final s in view.settlements) {
        final id = newUuid();
        ids.add(id);
        await db
            .into(db.tripExpenseTable)
            .insert(
              TripExpenseTableCompanion.insert(
                id: id,
                tripId: Value(tripId),
                title: '${view.nameOf(s.from)} paid ${view.nameOf(s.to)}',
                amount: s.amount,
                paidBy: Value(s.from),
                kind: const Value('settlement'),
                at: now,
                createdAt: now,
                updatedAt: now,
              ),
            );
        await db
            .into(db.tripShareTable)
            .insert(
              TripShareTableCompanion.insert(
                id: newUuid(),
                expenseId: id,
                personId: s.to,
                amount: s.amount,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
    });
    return ids;
  }

  // ── The line for a day ─────────────────────────────────────────────────

  Future<List<TripDayRow>> dayLines(String trip) =>
      (db.select(db.tripDayTable)
            ..where((d) => d.tripId.equals(trip) & d.deletedAt.isNull())
            ..orderBy([(d) => OrderingTerm.asc(d.day)]))
          .get();

  /// Keeps [line] for [day]; an empty one takes it away.
  Future<void> setDayLine(String trip, DateTime day, String line) async {
    final now = clock();
    final d = DateTime(day.year, day.month, day.day);
    final text = line.trim();
    await db.transaction(() async {
      await (db.update(db.tripDayTable)..where(
            (x) =>
                x.tripId.equals(trip) & x.day.equals(d) & x.deletedAt.isNull(),
          ))
          .write(
            TripDayTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
          );
      if (text.isEmpty) return;
      await db
          .into(db.tripDayTable)
          .insert(
            TripDayTableCompanion.insert(
              id: newUuid(),
              tripId: trip,
              day: d,
              line: text,
              createdAt: now,
              updatedAt: now,
            ),
          );
    });
  }

  // ── Photos ─────────────────────────────────────────────────────────────

  /// Attaches photos already copied into the app's folder.
  Future<void> addPhotos(String visitId, List<String> paths) async {
    final now = clock();
    await db.batch((b) {
      for (final p in paths) {
        b.insert(
          db.visitPhotoTable,
          VisitPhotoTableCompanion.insert(
            id: newUuid(),
            visitId: visitId,
            path: p,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    });
  }

  Future<void> removePhoto(String id) {
    final now = clock();
    return (db.update(db.visitPhotoTable)..where((p) => p.id.equals(id))).write(
      VisitPhotoTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
    );
  }

  static String _clean(String v, String error) {
    final t = v.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (t.isEmpty || t.length > 120) throw ArgumentError(error);
    return t[0].toUpperCase() + t.substring(1);
  }
}

/// A person to add to a new trip, with their food and drinks.
class PersonDraft {
  const PersonDraft(this.name, {this.diet, this.drinks = false});
  final String name;
  final Diet? diet;
  final bool drinks;

  PersonDraft copyWith({String? name, Diet? diet, bool? drinks}) => PersonDraft(
    name ?? this.name,
    diet: diet ?? this.diet,
    drinks: drinks ?? this.drinks,
  );
}
