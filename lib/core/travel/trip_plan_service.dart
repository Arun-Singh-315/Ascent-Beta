import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import '../utils/uuid.dart';
import 'booking_providers.dart';
import 'booking_service.dart';
import 'day_planner.dart';
import 'hubs.dart';
import 'intl_country_info.dart';
import 'ticket_parser.dart';
import 'travel_providers.dart';
import 'travel_service.dart';
import 'trip_facts.dart';

/// A planned trip with everything its screens need.
class TripPlan {
  const TripPlan({
    required this.trip,
    required this.row,
    required this.facts,
    required this.stops,
    required this.bookings,
  });
  final TripView trip;
  final TripPlanRow row;
  final TripFacts facts;

  /// By day, then in order; ones with no day come last.
  final List<TripStopRow> stops;
  final List<BookingView> bookings;

  String get id => row.id;
  DateTime get start => trip.trip.startDay!;
  int get dayCount {
    if (trip.trip.endDay == null) return 1;
    final raw = DateTime.utc(
          trip.trip.endDay!.year,
          trip.trip.endDay!.month,
          trip.trip.endDay!.day,
        )
        .difference(DateTime.utc(start.year, start.month, start.day))
        .inDays +
        1;
    return raw < 1 ? 1 : raw;
  }
  List<DateTime> get days => [
    for (var i = 0; i < dayCount; i++)
      DateTime(start.year, start.month, start.day + i),
  ];
  TripPace get pace => TripPace.from(row.pace);
  TripWay? get way => TripWay.from(row.way);
  bool get india =>
      row.lat > 6 && row.lat < 37.5 && row.lon > 68 && row.lon < 97.5;

  /// This plan with journeys ending when they really do.
  TripPlan arriving(Map<String, DateTime> at) => at.isEmpty
      ? this
      : TripPlan(
          trip: trip,
          row: row,
          facts: facts,
          stops: stops,
          bookings: [
            for (final b in bookings)
              at[b.id] == null
                  ? b
                  : BookingView(
                      b.row.copyWith(endAt: Value(at[b.id])),
                      b.seats,
                      files: b.files,
                    ),
          ],
        );

  List<TripStopRow> on(DateTime day) =>
      stops.where((s) => s.day != null && _same(s.day!, day)).toList();
  List<TripStopRow> get unplaced => stops.where((s) => s.day == null).toList();

  /// Where each day starts from: the booked room, else the middle of town.
  (double, double) get base {
    for (final b in bookings) {
      if (b.kind.name == 'stay' && b.row.lat != null && b.row.lon != null) {
        return (b.row.lat!, b.row.lon!);
      }
    }
    return (row.lat, row.lon);
  }
}

bool _same(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Further than an evening's journey: the first day goes in getting there.
bool overnight(TripWay? way, TripFacts f) => switch (way) {
  TripWay.train || TripWay.bus => (f.flyKm ?? 0) > 380,
  TripWay.drive => (f.drive?.minutes ?? 0) > 9 * 60,
  _ => false,
};

/// A good length when none was said: three days there, and one more when
/// the journey takes a night.
int usualDays(TripWay? way, TripFacts f) => (f.flyKm ?? 0) < 120
    ? 2
    : overnight(way, f)
    ? 4
    : 3;

/// Plans made in Travel: the one path that writes them.
class TripPlanService {
  TripPlanService(this.db, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() clock;
  late final travel = TravelService(db, clock: clock);
  late final bookings = BookingService(db, clock: clock);

  static DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);

  /// Keeps a trip: its people, its facts and a first plan for the days.
  /// With [tripId] the plan joins a trip that is already there.
  Future<String> save({
    required PlacePick to,
    required PlacePick? from,
    required DateTime start,
    required int days,
    required TripFacts facts,
    List<String> people = const [],
    TripPace pace = TripPace.slow,
    String? tripId,
  }) async {
    final first = _d(start);
    final last = DateTime(first.year, first.month, first.day + days - 1);
    final id = await db.transaction(() async {
      final String id;
      if (tripId == null) {
        id = await travel.createTrip(
          name: to.name,
          start: first,
          end: last,
          people: people,
        );
      } else {
        // A trip that began with a ticket: the plan joins it.
        id = tripId;
        await travel.editTrip(id, start: Value(first), end: Value(last));
        await (db.delete(db.tripPlanTable)..where((p) => p.id.equals(id))).go();
      }
      final now = clock();
      await db
          .into(db.tripPlanTable)
          .insert(
            TripPlanTableCompanion.insert(
              id: id,
              place: to.name,
              region: Value(to.about),
              photo: Value(facts.cover ?? to.photo),
              lat: to.lat,
              lon: to.lon,
              fromPlace: Value(from?.name),
              fromLat: Value(from?.lat),
              fromLon: Value(from?.lon),
              way: Value(waysFor(facts, india: to.india).firstOrNull?.name),
              pace: Value(pace.name),
              facts: Value(jsonEncode(facts.toJson())),
              createdAt: now,
              updatedAt: now,
            ),
          );
      return id;
    });
    await suggestStops(id);
    return id;
  }

  Future<TripPlan?> plan(String id) async {
    final row = await (db.select(
      db.tripPlanTable,
    )..where((p) => p.id.equals(id) & p.deletedAt.isNull())).getSingleOrNull();
    if (row == null) return null;
    final trip = await travel.trip(id);
    if (trip == null || trip.trip.startDay == null) return null;
    final stops = await bookings.stops(id);
    return TripPlan(
      trip: trip,
      row: row,
      facts: row.facts == null
          ? const TripFacts()
          : TripFacts.fromJson(jsonDecode(row.facts!) as Map<String, dynamic>),
      stops: [
        ...stops.where((s) => s.day != null),
        ...stops.where((s) => s.day == null),
      ],
      bookings: await bookings.bookings(tripId: id),
    );
  }

  /// Ensures a [TripPlanRow] exists for a real trip created outside the legacy
  /// plan wizard (e.g. Travel v2 Basics or ticket upload), so Days, Places,
  /// Checklist, and Papers never claim the trip was deleted.
  /// Returns null when the trip does not exist or has no dates yet.
  Future<TripPlan?> ensurePlan(
    String id, {
    String? fallbackFrom,
    String? fallbackPlace,
  }) async {
    final existing = await plan(id);
    if (existing != null) return existing;
    final trip = await travel.trip(id);
    if (trip == null || trip.trip.startDay == null) return null;

    final savedBookings = await bookings.bookings(tripId: id);
    final activeMoves = savedBookings
        .where((b) => !b.cancelled && b.kind.moves)
        .toList()
      ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
    final firstMove = activeMoves.firstOrNull;
    final stays = savedBookings
        .where((b) => !b.cancelled && b.kind == BookingKind.stay)
        .toList();

    final place = (fallbackPlace?.trim().isNotEmpty ?? false)
        ? fallbackPlace!.trim()
        : trip.trip.name.trim().isNotEmpty
        ? trip.trip.name.trim()
        : 'Trip';
    final fromPlace = (fallbackFrom?.trim().isNotEmpty ?? false)
        ? fallbackFrom!.trim()
        : firstMove?.row.fromPlace?.trim();

    final isIntlHint = detectCountryInfo([place, trip.trip.name]) != null;
    // Use neutral coordinates (0, 0) for unknown international places so
    // `TripPlan.india` does not falsely treat them as domestic India.
    double lat = isIntlHint ? 0.0 : 20.5937;
    double lon = isIntlHint ? 0.0 : 78.9629;
    final anchoredStay = stays.where((b) => b.row.lat != null && b.row.lon != null).firstOrNull;
    if (anchoredStay != null) {
      lat = anchoredStay.row.lat!;
      lon = anchoredStay.row.lon!;
    } else {
      try {
        final hubs = await Hubs.load();
        final match = hubs.named(place, air: true) ??
            hubs.named(place, air: false) ??
            hubs.named(firstMove?.row.toPlace, air: true) ??
            hubs.named(firstMove?.row.toPlace, air: false);
        if (match != null) {
          lat = match.lat;
          lon = match.lon;
        }
      } catch (_) {
        // Offline fallback coordinates stay fine until user searches online.
      }
    }

    final inferredWay = switch (firstMove?.kind) {
      BookingKind.flight => TripWay.fly.name,
      BookingKind.train => TripWay.train.name,
      BookingKind.bus => TripWay.bus.name,
      _ => null,
    };

    await db.transaction(() async {
      final hasRow = await (db.select(
        db.tripPlanTable,
      )..where((p) => p.id.equals(id))).getSingleOrNull();
      final now = clock();
      if (hasRow == null) {
        await db.into(db.tripPlanTable).insert(
          TripPlanTableCompanion.insert(
            id: id,
            place: place,
            lat: lat,
            lon: lon,
            fromPlace: Value(fromPlace),
            way: Value(inferredWay),
            pace: Value(TripPace.slow.name),
            facts: Value(jsonEncode(const TripFacts().toJson())),
            createdAt: now,
            updatedAt: now,
          ),
        );
      } else if (hasRow.deletedAt != null) {
        await (db.update(db.tripPlanTable)..where((p) => p.id.equals(id))).write(
          TripPlanTableCompanion(
            deletedAt: const Value(null),
            updatedAt: Value(now),
          ),
        );
      }
    });
    return plan(id);
  }

  Future<void> _edit(String id, TripPlanTableCompanion c) =>
      (db.update(db.tripPlanTable)..where((p) => p.id.equals(id))).write(
        c.copyWith(updatedAt: Value(clock())),
      );

  Future<void> setFacts(String id, TripFacts f) async {
    await _edit(
      id,
      TripPlanTableCompanion(
        facts: Value(jsonEncode(f.toJson())),
        photo: f.cover == null ? const Value.absent() : Value(f.cover),
      ),
    );
    // Photos can arrive after the stops were chosen.
    for (final x in f.places) {
      if (x.photo == null) continue;
      await (db.update(db.tripStopTable)..where(
            (s) =>
                s.tripId.equals(id) & s.name.equals(x.name) & s.photo.isNull(),
          ))
          .write(TripStopTableCompanion(photo: Value(x.photo)));
    }
  }

  Future<void> setWay(String id, TripWay way) async {
    await _edit(id, TripPlanTableCompanion(way: Value(way.name)));
    await replan(id);
  }

  Future<void> setPace(String id, TripPace pace) async {
    await _edit(id, TripPlanTableCompanion(pace: Value(pace.name)));
    await suggestStops(id);
  }

  Future<void> setOwnStay(String id, bool own) =>
      _edit(id, TripPlanTableCompanion(ownStay: Value(own)));

  Future<void> setFrom(String id, PlacePick from) => _edit(
    id,
    TripPlanTableCompanion(
      fromPlace: Value(from.name),
      fromLat: Value(from.lat),
      fromLon: Value(from.lon),
    ),
  );

  Future<void> setDates(String id, DateTime start, int days) async {
    final s = _d(start);
    await travel.editTrip(
      id,
      start: Value(s),
      end: Value(DateTime(s.year, s.month, s.day + days - 1)),
    );
    await replan(id);
  }

  /// How long the way there takes by [TripPlan.way], roughly when only the
  /// distance is known.
  static int _journey(TripPlan p) => switch (p.way) {
    TripWay.drive when p.facts.drive != null => p.facts.drive!.minutes,
    TripWay.fly => 5 * 60,
    _ => ((p.facts.flyKm ?? 0) * 1.5).round(),
  };

  /// The clock to plan by, or null once the trip is over.
  DateTime? _nowFor(TripPlan p) {
    if (p.days.isEmpty) return null;
    final now = clock();
    return p.days.last.isBefore(_d(now)) ? null : now;
  }

  /// The hours each day really has for seeing places, after journeys. With
  /// [now], hours already gone don't count.
  static List<DayWindow> windows(TripPlan p, {DateTime? now}) {
    final days = p.days;
    final rides = [
      for (final b in p.bookings)
        if (b.kind.moves && b.row.status != 'cancelled') b.row,
    ]..sort((a, b) => a.startAt.compareTo(b.startAt));
    final far = (p.facts.flyKm ?? 0) > 120;
    final night = overnight(p.way, p.facts);
    final middle = DateTime.utc(
      p.start.year,
      p.start.month,
      p.start.day,
    ).add(Duration(hours: days.length * 12));
    final hop =
        (p.way == TripWay.fly ? p.facts.airport : p.facts.station)?.road;
    // Pick the return leg smartly on multi-city trips (preferring a ride whose
    // destination matches the origin city) instead of blindly splitting at the
    // trip midpoint and wiping out sightseeing on middle-leg days.
    final origin = p.row.fromPlace?.trim() ?? '';
    final backRows = <BookingRow>[];
    final thereRows = <BookingRow>[];
    if (rides.length >= 2) {
      BookingRow? matchedBack;
      if (origin.isNotEmpty) {
        for (final r in rides.reversed) {
          final dest = r.toPlace?.trim() ?? '';
          if (dest.isNotEmpty && placeMatchesCity(dest, origin)) {
            matchedBack = r;
            break;
          }
        }
      }
      matchedBack ??= rides.last;
      if (!DateTime.utc(
        matchedBack.startAt.year,
        matchedBack.startAt.month,
        matchedBack.startAt.day,
        matchedBack.startAt.hour,
        matchedBack.startAt.minute,
      ).isBefore(middle) ||
          origin.isNotEmpty) {
        backRows.add(matchedBack);
      }
      for (final r in rides) {
        if (!backRows.contains(r)) thereRows.add(r);
      }
    } else if (rides.length == 1) {
      final r = rides.single;
      final rUtc = DateTime.utc(
        r.startAt.year,
        r.startAt.month,
        r.startAt.day,
        r.startAt.hour,
        r.startAt.minute,
      );
      if (rUtc.isBefore(middle)) {
        thereRows.add(r);
      } else {
        backRows.add(r);
      }
    }
    final out = <DayWindow>[];
    for (final (i, day) in days.indexed) {
      var from = 9 * 60, to = 20 * 60;
      final there = thereRows;
      final back = backRows;
      if (there.isNotEmpty) {
        // Only the earliest outbound leg delays arrival on the first days;
        // intermediate city-hop legs on multi-city trips shouldn't blank out
        // the entire start of the trip.
        final r = there.first;
        final end = r.endAt ?? r.startAt.add(const Duration(hours: 4));
        if (_d(end).isAfter(day)) {
          to = from; // Still on the way.
        } else if (_same(end, day)) {
          final at = end.hour * 60 + end.minute + 45 + (hop?.minutes ?? 30);
          if (at > from) from = at;
        }
      } else if (far && i == 0) {
        if (night && days.length > 1) {
          to = from;
        } else {
          from = math.max(
            12 * 60,
            p.way == TripWay.drive ? 8 * 60 + _journey(p) : 0,
          );
        }
      }
      // "Let's go today": the road still has to be driven.
      final made = p.row.createdAt;
      if (i == 0 && there.isEmpty && _same(made, day)) {
        from = math.max(from, made.hour * 60 + made.minute + _journey(p) + 15);
      }
      if (back.isNotEmpty) {
        for (final r in back) {
          if (_same(r.startAt, day)) {
            final at =
                r.startAt.hour * 60 +
                r.startAt.minute -
                60 -
                (hop?.minutes ?? 30);
            if (at < to) to = at;
          } else if (r.startAt.isBefore(day)) {
            to = from;
          }
        }
      } else if (far && i == days.length - 1 && days.length > 1) {
        to = 15 * 60;
      }
      if (now != null && day.isBefore(_d(now))) {
        to = from;
      } else if (now != null && _same(day, now)) {
        from = math.max(from, now.hour * 60 + now.minute);
      }
      out.add(DayWindow(day, from: from, to: to));
    }
    return out;
  }

  static NearbyPlace _place(TripStopRow s) => NearbyPlace(
    name: s.name,
    about: s.about,
    photo: s.photo,
    lat: s.lat!,
    lon: s.lon!,
    meters: 0,
  );

  /// As many of the best places as the days and pace hold, keeping the ones
  /// asked for by name.
  ///
  /// What the person left out stays out, unless they ask for a [fresh] pick.
  Future<void> suggestStops(String id, {bool fresh = false}) async {
    final p = await plan(id);
    if (p == null || p.facts.places.isEmpty) return;
    final no = fresh ? const <String>{} : await bookings.leftOut(id);
    final must = p.stops.where((s) => s.must || s.doneAt != null).toList();
    final (lat, lon) = p.base;
    final names = {for (final s in must) s.name};
    // Offer the planner a few more than fit; it keeps what works together.
    final hours = windows(p, now: _nowFor(p));
    final hold = hours.where((w) => w.usable).length * p.pace.perDay + 2;
    final got = planDays(
      [
        for (final s in must)
          if (s.lat != null) _place(s),
        ...p.facts.places
            .where(
              (x) =>
                  !names.contains(x.name) && !no.contains(x.name.toLowerCase()),
            )
            .take((hold - must.length).clamp(0, 60)),
      ],
      hours,
      lat: lat,
      lon: lon,
      pace: p.pace,
      must: names,
      sunset: (d) => p.facts.on(d)?.sunset,
    );
    final chosen = [
      for (final d in got.days)
        for (final t in d) t.place,
    ];
    await choose(id, [
      for (final x in chosen)
        if (!names.contains(x.name)) x,
    ], keepMust: true);
  }

  /// Makes [places] the trip's places; what's no longer chosen goes.
  Future<void> choose(
    String id,
    List<NearbyPlace> places, {
    bool keepMust = false,
  }) async {
    await db.transaction(() async {
      final now = clock();
      final have = await bookings.stops(id);
      final want = {for (final p in places) p.name.toLowerCase()};
      for (final s in have) {
        if (want.contains(s.name.toLowerCase())) continue;
        if (s.doneAt != null || (keepMust && s.must)) continue;
        // The planner's own change leaves no trace; yours is remembered.
        if (keepMust) {
          await (db.delete(
            db.tripStopTable,
          )..where((x) => x.id.equals(s.id))).go();
          continue;
        }
        await (db.update(
          db.tripStopTable,
        )..where((x) => x.id.equals(s.id))).write(
          TripStopTableCompanion(deletedAt: Value(now), updatedAt: Value(now)),
        );
      }
      await bookings.addStops(id, places);
    });
    await replan(id);
  }

  /// One place more, asked for by name.
  Future<void> addMust(String id, NearbyPlace place) async {
    await bookings.addStops(id, [place]);
    await (db.update(db.tripStopTable)..where(
          (s) =>
              s.tripId.equals(id) &
              s.deletedAt.isNull() &
              s.name.lower().equals(place.name.toLowerCase()),
        ))
        .write(
          TripStopTableCompanion(
            must: const Value(true),
            updatedAt: Value(clock()),
          ),
        );
    await replan(id);
  }

  /// Works the days out again for the places the trip has.
  Future<void> replan(String id) async {
    final p = await plan(id);
    if (p == null) return;
    final (lat, lon) = p.base;
    final seen = p.stops.where((s) => s.doneAt != null).toList();
    final open = [
      for (final s in p.stops)
        if (s.doneAt == null && s.lat != null && s.lon != null) s,
    ];
    final order = {for (final (i, f) in p.facts.places.indexed) f.name: i};
    open.sort((a, b) => (order[a.name] ?? 50).compareTo(order[b.name] ?? 50));
    final got = planDays(
      open.map(_place).toList(),
      windows(p, now: _nowFor(p)),
      lat: lat,
      lon: lon,
      pace: p.pace,
      must: {
        for (final s in open)
          if (s.must) s.name,
      },
      sunset: (d) => p.facts.on(d)?.sunset,
    );
    final byName = {for (final s in open) s.name: s};
    await db.transaction(() async {
      final placed = <String>{};
      for (final (i, day) in got.days.indexed) {
        for (final (n, t) in day.indexed) {
          final s = byName[t.place.name]!;
          placed.add(s.id);
          await _time(s.id, p.days[i], n + seen.length, t);
        }
      }
      for (final s in open) {
        if (!placed.contains(s.id)) {
          await _write(
            s.id,
            const TripStopTableCompanion(
              day: Value(null),
              startMin: Value(null),
              minutes: Value(null),
            ),
          );
        }
      }
      // Clear out-of-range days on manual stops so refit() doesn't loop forever.
      for (final s in p.stops) {
        if ((s.lat == null || s.lon == null) &&
            s.day != null &&
            !p.days.any((d) => _same(d, s.day!))) {
          await _write(
            s.id,
            const TripStopTableCompanion(day: Value(null)),
          );
        }
      }
    });
  }

  /// A ticket or room was added or changed: the same stops at new times.
  /// Days are only planned again when something no longer works.
  /// [arrivals] are real arrival times by booking, when a train runs late.
  Future<void> refit(
    String id, {
    Map<String, DateTime> arrivals = const {},
  }) async {
    final p = (await plan(id))?.arriving(arrivals);
    if (p == null) return;
    var broken = p.unplaced.isNotEmpty;
    final fitted = <(String, DateTime, int, TimedStop)>[];
    for (final d in p.days) {
      final rows = [
        for (final s in p.on(d))
          if (s.lat != null && s.lon != null) s,
      ];
      for (final (n, t) in timesFor(p, d, now: _nowFor(p)).indexed) {
        if (t.late) broken = true;
        fitted.add((rows[n].id, d, n, t));
      }
    }
    // Days that fell outside the trip.
    if (p.stops.any(
      (s) => s.day != null && !p.days.any((d) => _same(d, s.day!)),
    )) {
      broken = true;
    }
    if (broken) return replan(id);
    await db.transaction(() async {
      for (final (stop, d, n, t) in fitted) {
        await _time(stop, d, n, t);
      }
    });
  }

  Future<void> _write(String stop, TripStopTableCompanion c) =>
      (db.update(db.tripStopTable)..where((s) => s.id.equals(stop))).write(
        c.copyWith(updatedAt: Value(clock())),
      );
  Future<void> _time(String stop, DateTime day, int at, TimedStop t) => _write(
    stop,
    TripStopTableCompanion(
      day: Value(_d(day)),
      position: Value(at),
      startMin: Value(t.start),
      minutes: Value(t.minutes),
    ),
  );

  /// Times for one day as it stands, with lunch and travel in between. With
  /// [now], places already seen keep their time and the rest follow from now.
  static List<TimedStop> timesFor(TripPlan p, DateTime day, {DateTime? now}) {
    final i = p.days.indexWhere((d) => _same(d, day));
    final list = [
      for (final s in p.on(day))
        if (s.lat != null && s.lon != null) s,
    ];
    if (i < 0 || list.isEmpty) return const [];
    final (lat, lon) = p.base;
    bool gone(TripStopRow s) =>
        now != null && (s.doneAt != null || day.isBefore(_d(now)));
    final ahead = timeDay(
      [
        for (final s in list)
          if (!gone(s)) _place(s),
      ],
      windows(p, now: now)[i],
      lat: lat,
      lon: lon,
      pace: p.pace,
      sunset: p.facts.on(day)?.sunset,
    ).iterator;
    return [
      for (final s in list)
        if (gone(s))
          TimedStop(
            place: _place(s),
            start: s.startMin ?? 9 * 60,
            minutes: s.minutes ?? 60,
            travel: 0,
          )
        else
          (ahead..moveNext()).current,
    ];
  }

  /// Puts [stop] at place [index] on [day] and shifts the times around it.
  /// The person chose this, so nothing else is moved to another day.
  Future<void> move(
    String id,
    String stop, {
    required DateTime? day,
    int index = 99,
  }) async {
    await db.transaction(() async {
      final p = await plan(id);
      final s = p?.stops.where((x) => x.id == stop).firstOrNull;
      if (p == null || s == null) return;
      if (day == null) {
        await _write(
          stop,
          const TripStopTableCompanion(
            day: Value(null),
            startMin: Value(null),
            minutes: Value(null),
          ),
        );
      } else {
        final there = p.on(day).where((x) => x.id != stop).toList();
        there.insert(index.clamp(0, there.length), s);
        for (final (n, x) in there.indexed) {
          await _write(
            x.id,
            TripStopTableCompanion(day: Value(_d(day)), position: Value(n)),
          );
        }
      }
      final after = (await plan(id))!;
      for (final d in {?day, ?s.day}) {
        final rows = [
          for (final x in after.on(d))
            if (x.lat != null && x.lon != null) x,
        ];
        for (final (n, t) in timesFor(after, d, now: _nowFor(after)).indexed) {
          await _time(rows[n].id, d, n, t);
        }
      }
    });
  }

  /// Adds a user-typed place directly offline (no coordinates or internet needed),
  /// optionally pinned to a specific [day] and [startMin] (minutes after midnight).
  Future<String> addManualStop(
    String tripId, {
    required String name,
    DateTime? day,
    int? startMin,
    int minutes = 90,
    String? about,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('Give the place a name.');
    final safeStartMin = startMin?.clamp(0, 1439);
    final safeMinutes = minutes < 1 ? 60 : minutes;
    DateTime? safeDay = day == null ? null : _d(day);
    final p = await plan(tripId);
    if (safeDay != null && p != null && p.days.isNotEmpty) {
      if (!p.days.any((d) => _same(d, safeDay!))) {
        safeDay = safeDay.isBefore(p.days.first) ? p.days.first : p.days.last;
      }
    }
    final now = clock();
    final id = newUuid();
    final existing = await bookings.stops(tripId);
    final pos = safeDay == null
        ? existing.length
        : existing.where((s) => s.day != null && _same(s.day!, safeDay!)).length;
    await db.into(db.tripStopTable).insert(
      TripStopTableCompanion.insert(
        id: id,
        tripId: tripId,
        name: clean,
        about: Value(about?.trim().isEmpty ?? true ? null : about!.trim()),
        day: Value(safeDay),
        position: Value(pos),
        startMin: Value(safeStartMin),
        minutes: Value(safeMinutes),
        must: const Value(true),
        createdAt: now,
        updatedAt: now,
      ),
    );
    return id;
  }

  /// Updates a stop's exact day, start time, duration, or note.
  Future<void> updateStopSchedule(
    String stopId, {
    DateTime? day,
    bool clearDay = false,
    int? startMin,
    bool clearStartMin = false,
    int? minutes,
    String? about,
  }) => _write(
    stopId,
    TripStopTableCompanion(
      day: clearDay
          ? const Value(null)
          : (day == null ? const Value.absent() : Value(_d(day))),
      startMin: clearStartMin
          ? const Value(null)
          : (startMin == null
              ? const Value.absent()
              : Value(startMin.clamp(0, 1439))),
      minutes: minutes == null
          ? const Value.absent()
          : Value(minutes < 1 ? 60 : minutes),
      about: about == null
          ? const Value.absent()
          : Value(about.trim().isEmpty ? null : about.trim()),
    ),
  );

  /// People from earlier trips, the most often first.
  Future<List<String>> companions({int limit = 6}) async {
    final rows = await db
        .customSelect(
          'SELECT p.name AS n, COUNT(DISTINCT p.trip_id) AS c, '
          'MAX(p.created_at) AS m FROM ${db.tripPersonTable.actualTableName} p '
          'JOIN ${db.tripTable.actualTableName} t ON t.id = p.trip_id '
          'AND t.deleted_at IS NULL WHERE p.is_me = 0 AND p.deleted_at IS NULL '
          'GROUP BY LOWER(p.name) ORDER BY c DESC, m DESC LIMIT ?',
          variables: [Variable.withInt(limit)],
        )
        .get();
    return [for (final r in rows) r.read<String>('n')];
  }
}

final tripPlanServiceProvider = Provider<TripPlanService>(
  (ref) => TripPlanService(ref.watch(databaseProvider)),
);

final tripPlanProvider = FutureProvider.autoDispose.family<TripPlan?, String>((
  ref,
  id,
) {
  ref
    ..watch(bookingChangesProvider)
    ..watch(tripProvider(id));
  return ref.watch(tripPlanServiceProvider).plan(id);
});
