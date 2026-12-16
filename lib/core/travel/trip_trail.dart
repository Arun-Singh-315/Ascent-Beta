import 'dart:math' as math;

import '../database/app_database.dart';
import 'booking_service.dart' show BookingView;
import 'hubs.dart';
import 'nearby_finder.dart' show metersBetween;
import 'ticket_parser.dart';
import 'travel_service.dart';
import 'trip_plan_service.dart';

/// Somewhere you stayed a while, read from the path.
class Pause {
  const Pause({
    required this.lat,
    required this.lon,
    required this.from,
    required this.to,
    required this.points,
  });
  final double lat, lon;
  final DateTime from, to;

  /// Ids of the points it is made of.
  final List<String> points;
  int get minutes => to.difference(from).inMinutes;
  int metersTo(double la, double lo) => metersBetween(lat, lon, la, lo);
}

/// Where the path stood still for at least [minMinutes].
///
/// The phone reports only when it moves, so one point can stand for a long
/// stay: it lasted until the next point, if that one is still close (a car
/// is most of a kilometre off by its first reading). A long
/// silence that ends far away (no signal, phone off) proves nothing. While
/// following, the last point counts as here until [now].
List<Pause> pausesOf(
  List<TripPointRow> path, {
  DateTime? now,
  int radius = 150,
  int minMinutes = 10,
}) {
  final out = <Pause>[];
  var i = 0;
  while (i < path.length) {
    final a = path[i];
    var j = i + 1;
    while (j < path.length &&
        metersBetween(a.lat, a.lon, path[j].lat, path[j].lon) <= radius) {
      j++;
    }
    final last = path[j - 1];
    final next = j < path.length ? path[j] : null;
    final to = next == null
        ? now ?? last.at
        : metersBetween(last.lat, last.lon, next.lat, next.lon) <= 1200 ||
              next.at.difference(last.at).inMinutes < 5
        ? next.at
        : last.at;
    if (to.difference(a.at).inMinutes >= minMinutes) {
      final group = path.sublist(i, j);
      out.add(
        Pause(
          lat: group.fold(0.0, (s, p) => s + p.lat) / group.length,
          lon: group.fold(0.0, (s, p) => s + p.lon) / group.length,
          from: a.at,
          to: to,
          points: [for (final p in group) p.id],
        ),
      );
      i = j;
    } else {
      i++;
    }
  }
  return out;
}

/// Kilometres along the path.
double trailKm(List<TripPointRow> path) {
  var m = 0;
  for (var i = 1; i < path.length; i++) {
    m += metersBetween(
      path[i - 1].lat,
      path[i - 1].lon,
      path[i].lat,
      path[i].lon,
    );
  }
  return m / 1000;
}

// ── On the train ──────────────────────────────────────────────────────────

/// How far a journey has come, from where the phone is.
class RideProgress {
  const RideProgress({
    required this.done,
    required this.kmLeft,
    this.passing,
    this.eta,
    this.soonest,
    this.lateBy = 0,
  });

  /// 0 to 1.
  final double done;
  final int kmLeft;

  /// The station going by now.
  final Hub? passing;

  /// When it should arrive as it is going; null when that can't be told.
  final DateTime? eta;

  /// The earliest it could be there, making up time all the way. Alarms use
  /// this one: waking early is a nuisance, waking late is the wrong station.
  final DateTime? soonest;

  /// Minutes behind the ticket; 0 when on time, or not known.
  final int lateBy;
}

/// Reads [path] against the ticket. Null without a place to go to or a
/// recent location.
RideProgress? rideProgress(
  BookingView ride,
  List<TripPointRow> path,
  DateTime now, {
  required Hub? from,
  required Hub? to,
  Hubs? hubs,
}) {
  final here = path.lastOrNull;
  if (to == null ||
      here == null ||
      now.difference(here.at) > const Duration(minutes: 40)) {
    return null;
  }
  final left = metersBetween(here.lat, here.lon, to.lat, to.lon) / 1000;
  final gone = from == null
      ? 0.0
      : metersBetween(here.lat, here.lon, from.lat, from.lon) / 1000;
  final done = gone + left < 1 ? 1.0 : gone / (gone + left);
  final start = ride.row.startAt;
  final due = ride.row.startTimed && ride.row.endTimed ? ride.row.endAt : null;
  DateTime? eta, soonest;
  var behind = 0, rough = 20;
  if (from != null && due != null && due.isAfter(start)) {
    // Against the ticket: how late it is at this point of the way. This
    // holds while it halts, and from the first minute.
    final whole = due.difference(start);
    final late = now.difference(start.add(whole * done));
    eta = late.isNegative ? due : due.add(late);
    final sooner = now.add(whole * (1 - done) * .75);
    soonest = sooner.isAfter(due) ? sooner : due;
    behind = late.inMinutes;
    // Trains don't keep one pace: a long way allows a longer doubt.
    rough = math.max(20, (whole.inMinutes * .04).round());
  } else {
    // Only the speed since it left, over half an hour to average out halts.
    final half = now.subtract(const Duration(minutes: 30));
    final since = half.isAfter(start) ? half : start;
    final old = path.where((p) => !p.at.isBefore(since)).firstOrNull ?? here;
    final hours = now.difference(old.at).inSeconds / 3600;
    final speed = hours < .2
        ? 0.0
        : metersBetween(old.lat, old.lon, here.lat, here.lon) / 1000 / hours;
    if (speed >= 15) {
      // Rails bend: a fifth longer than the straight line.
      eta = now.add(Duration(minutes: (left * 1.2 / speed * 60).round()));
      soonest = now.add(Duration(minutes: (left * .9 / speed * 60).round()));
    }
  }
  return RideProgress(
    done: done.clamp(0, 1),
    kmLeft: left.round(),
    passing: hubs?.passing(here.lat, here.lon),
    eta: eta,
    soonest: soonest,
    // A guess this rough only counts once it is clearly behind.
    lateBy: behind >= rough ? behind : 0,
  );
}

// ── Now and next ──────────────────────────────────────────────────────────

enum TripPhase { before, setOut, riding, landed, there, over }

/// What is happening on a trip this minute.
class TripMoment {
  const TripMoment(
    this.phase, {
    this.ride,
    this.progress,
    this.leaveAt,
    this.home = false,
    this.here,
    this.since,
    this.next,
    this.nextMeters,
  });
  final TripPhase phase;

  /// The journey about to start, under way, or just finished.
  final BookingView? ride;
  final RideProgress? progress;
  final DateTime? leaveAt;

  /// [ride] is the one back home.
  final bool home;

  /// The place you are at, and since when.
  final String? here;
  final DateTime? since;
  final TripStopRow? next;
  final int? nextMeters;
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Close enough to count as being at a planned place: temple grounds,
/// gardens and waterfalls are big, and the pin may be at the far gate.
const atPlaceMeters = 300;

TripMoment tripMoment(
  TripView trip, {
  TripPlan? plan,
  List<BookingView> bookings = const [],
  List<TripPointRow> path = const [],
  Hubs? hubs,
  required DateTime now,
}) {
  if (trip.ended) return const TripMoment(TripPhase.over);
  final rides = bookings.where((b) => b.kind.moves && !b.cancelled).toList();
  final last = path.lastOrNull;
  final fresh =
      last != null && now.difference(last.at) < const Duration(hours: 2)
      ? last
      : null;
  final start = trip.trip.startDay, end = trip.trip.endDay;
  bool goesHome(BookingView r) =>
      end != null &&
      rides.length > 1 &&
      identical(r, rides.last) &&
      !r.row.startAt.isBefore(end);

  Hub? hub(BookingView r, String? place) =>
      hubs?.named(place, air: r.kind == BookingKind.flight);

  for (final r in rides) {
    final to = hub(r, r.row.toPlace);
    final toGo = fresh == null || to == null
        ? null
        : metersBetween(fresh.lat, fresh.lon, to.lat, to.lon);
    if (now.isBefore(r.row.startAt)) {
      // The hours before it leaves.
      if (r.row.startAt.difference(now) > const Duration(hours: 5) ||
          !r.row.startTimed) {
        break;
      }
      final road = plan == null
          ? 30
          : goesHome(r)
          ? (r.kind == BookingKind.flight
                        ? plan.facts.airport
                        : plan.facts.station)
                    ?.road
                    ?.minutes ??
                30
          : 45;
      final spare = r.kind == BookingKind.flight ? 120 : 45;
      return TripMoment(
        TripPhase.setOut,
        ride: r,
        home: goesHome(r),
        leaveAt: r.row.startAt.subtract(Duration(minutes: road + spare)),
      );
    }
    final due = r.until;
    final arrived = toGo != null && toGo < 3000;
    // Past its time but the phone is still far off: it is running late.
    final still = toGo != null && toGo > 8000
        ? now.isBefore(due.add(const Duration(hours: 14)))
        : now.isBefore(due);
    if (!arrived && still) {
      return TripMoment(
        TripPhase.riding,
        ride: r,
        home: goesHome(r),
        progress: rideProgress(
          r,
          path,
          now,
          from: hub(r, r.row.fromPlace),
          to: to,
          hubs: hubs,
        ),
      );
    }
    final near = arrived || fresh == null;
    if (near &&
        now.isBefore(due.add(const Duration(minutes: 90))) &&
        now.isAfter(due.subtract(const Duration(hours: 3)))) {
      return TripMoment(TripPhase.landed, ride: r, home: goesHome(r));
    }
  }

  final today = DateTime(now.year, now.month, now.day);
  if (start != null && today.isBefore(start)) {
    return const TripMoment(TripPhase.before);
  }
  if (end != null && today.isAfter(end)) {
    return const TripMoment(TripPhase.over);
  }

  final stops = [
    for (final s in plan?.stops ?? const <TripStopRow>[])
      if (s.day != null && _sameDay(s.day!, now)) s,
  ];
  String? here;
  DateTime? since;
  if (fresh != null) {
    final stay = pausesOf(path, now: now, minMinutes: 1).lastOrNull;
    since = stay != null && stay.points.contains(fresh.id) ? stay.from : null;
    var best = atPlaceMeters + 1;
    void near(String name, double? la, double? lo) {
      if (la == null || lo == null) return;
      final m = metersBetween(fresh.lat, fresh.lon, la, lo);
      if (m < best) {
        best = m;
        here = name;
      }
    }

    for (final v in trip.visits) {
      if (_sameDay(v.at, now)) near(v.name, v.lat, v.lon);
    }
    for (final s in plan?.stops ?? const <TripStopRow>[]) {
      near(s.name, s.lat, s.lon);
    }
    for (final b in bookings) {
      if (b.kind == BookingKind.stay) near(b.row.title, b.row.lat, b.row.lon);
    }
  }
  final open = [
    for (final s in stops)
      if (s.doneAt == null && s.name != here) s,
  ];
  // A place whose time is long past was left out, not next.
  final next =
      open
          .where(
            (s) =>
                s.startMin == null ||
                now.hour * 60 + now.minute <
                    s.startMin! + math.max(s.minutes ?? 60, 60) + 60,
          )
          .firstOrNull ??
      open.lastOrNull;
  return TripMoment(
    TripPhase.there,
    here: here,
    since: since,
    next: next,
    nextMeters: fresh == null || next?.lat == null || next?.lon == null
        ? null
        : metersBetween(fresh.lat, fresh.lon, next!.lat!, next.lon!),
  );
}
