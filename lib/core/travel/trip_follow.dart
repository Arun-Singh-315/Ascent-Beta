import 'dart:async';
import 'dart:io' show Platform;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../database/app_database.dart';
import '../providers/database_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/uuid.dart';
import 'here_locator.dart' show HereProblem;
import 'hubs.dart';
import 'nearby_finder.dart' show metersBetween;
import 'ticket_parser.dart';
import 'travel_service.dart';
import 'trip_checks.dart';
import 'trip_plan_service.dart';
import 'trip_trail.dart';

/// One reading from the phone.
typedef Fix = ({double lat, double lon, double accuracy, DateTime at});

/// Where readings come from. Tests use a fake.
abstract class TrailSource {
  /// Null when the phone lets Ascent follow. Asks only when [ask].
  Future<HereProblem?> ready({required bool ask});
  Stream<Fix> fixes();
}

/// The phone's location, kept going with the screen off by Android's own
/// "in use" notification. It needs no "all the time" permission, because it
/// only ever starts while Ascent is open.
class DeviceTrailSource implements TrailSource {
  const DeviceTrailSource();

  @override
  Future<HereProblem?> ready({required bool ask}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return HereProblem.locationOff;
      }
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied && ask) {
        p = await Geolocator.requestPermission();
      }
      return p == LocationPermission.always ||
              p == LocationPermission.whileInUse
          ? null
          : HereProblem.permissionDenied;
    } catch (_) {
      return HereProblem.noFix;
    }
  }

  @override
  Stream<Fix> fixes() =>
      Geolocator.getPositionStream(
        locationSettings: Platform.isAndroid
            ? AndroidSettings(
                accuracy: LocationAccuracy.high,
                // The phone's own reading, so no Google pop-up can stop it.
                forceLocationManager: true,
                // A reading when you have moved, at most three a minute: enough
                // for a path, kind to the battery.
                distanceFilter: 40,
                intervalDuration: const Duration(seconds: 20),
                foregroundNotificationConfig:
                    const ForegroundNotificationConfig(
                      notificationTitle: 'Following your trip',
                      notificationText:
                          'Your path is kept in Ascent, never shared',
                      notificationChannelName: 'Trip path',
                      setOngoing: true,
                    ),
              )
            : const LocationSettings(
                accuracy: LocationAccuracy.high,
                distanceFilter: 40,
              ),
      ).map(
        (p) => (
          lat: p.latitude,
          lon: p.longitude,
          accuracy: p.accuracy,
          at: p.timestamp.toLocal(),
        ),
      );
}

final trailSourceProvider = Provider<TrailSource>(
  (_) => const DeviceTrailSource(),
);

/// Keeps the path of a trip and turns it into places seen.
class TrailService {
  TrailService(this.db, {DateTime Function()? clock, this.hubs})
    : clock = clock ?? DateTime.now,
      plans = TripPlanService(db, clock: clock),
      checks = TripCheckService(db, clock: clock);
  final AppDatabase db;
  final DateTime Function() clock;
  final Future<Hubs> Function()? hubs;
  final TripPlanService plans;
  final TripCheckService checks;

  SimpleSelectStatement<$TripPointTableTable, TripPointRow> _of(String trip) =>
      db.select(db.tripPointTable)
        ..where((p) => p.tripId.equals(trip) & p.deletedAt.isNull())
        ..orderBy([(p) => OrderingTerm.asc(p.at)]);
  Future<List<TripPointRow>> path(String trip) => _of(trip).get();
  Stream<List<TripPointRow>> watch(String trip) => _of(trip).watch();

  /// Keeps one reading, unless it is too vague or a wild jump.
  Future<bool> add(String trip, Fix f) async {
    if (f.accuracy > 120) return false;
    final last =
        await (db.select(db.tripPointTable)
              ..where((p) => p.tripId.equals(trip) & p.deletedAt.isNull())
              ..orderBy([(p) => OrderingTerm.desc(p.at)])
              ..limit(1))
            .getSingleOrNull();
    if (last != null) {
      final s = f.at.difference(last.at).inSeconds;
      if (s <= 0) return false;
      final m = metersBetween(last.lat, last.lon, f.lat, f.lon);
      // Faster than a plane within a minute is a bad reading.
      if (s < 60 && m / s > 280) return false;
    }
    final now = clock();
    await db
        .into(db.tripPointTable)
        .insert(
          TripPointTableCompanion.insert(
            id: newUuid(),
            tripId: trip,
            lat: f.lat,
            lon: f.lon,
            at: f.at,
            createdAt: now,
            updatedAt: now,
          ),
        );
    return true;
  }

  /// Planned places you have stood at become places seen, and are ticked
  /// off the plan. Safe to run again and again.
  Future<void> settle(String trip, {bool following = false}) async {
    final t = await plans.travel.trip(trip);
    if (t == null) return;
    final p = await plans.plan(trip);
    final now = clock();
    final today = DateTime(now.year, now.month, now.day);
    final path = [
      for (final x in await this.path(trip))
        if (!x.at.isBefore(today)) x,
    ];
    for (final s in pausesOf(path, now: following ? now : null)) {
      // Sleeping next to a temple is not a visit to it.
      if (s.from.hour < 4 || s.from.hour > 21) continue;
      TripStopRow? best;
      var least = atPlaceMeters + 1;
      for (final stop in p?.stops ?? const <TripStopRow>[]) {
        if (stop.lat == null || stop.lon == null) continue;
        final m = s.metersTo(stop.lat!, stop.lon!);
        if (m < least) {
          least = m;
          best = stop;
        }
      }
      if (best == null || best.doneAt != null) continue;
      final hotel = p!.bookings
          .where((b) => b.kind == BookingKind.stay && b.row.lat != null)
          .any((b) => s.metersTo(b.row.lat!, b.row.lon!) < least);
      if (hotel) continue;
      await seen(trip, best, at: s.from);
    }
  }

  /// [stop] is done: ticked on the plan and kept among the trip's places.
  Future<String?> seen(String trip, TripStopRow stop, {DateTime? at}) async {
    final t = await plans.travel.trip(trip);
    if (t == null) return null;
    final when = at ?? clock();
    await (db.update(
      db.tripStopTable,
    )..where((s) => s.id.equals(stop.id))).write(
      TripStopTableCompanion(doneAt: Value(when), updatedAt: Value(clock())),
    );
    final had = t.visits.any(
      (v) =>
          v.at.year == when.year &&
          v.at.month == when.month &&
          v.at.day == when.day &&
          v.name.toLowerCase() == stop.name.toLowerCase(),
    );
    if (had) return null;
    return plans.travel.addVisit(
      name: stop.name,
      fix: stop.lat == null ? null : LocationFix(stop.lat!, stop.lon!),
      at: when,
      kind: 'sight',
      tripId: Value(trip),
    );
  }

  /// Takes [seen] back.
  Future<void> unsee(String stop, String? visit) async {
    await (db.update(db.tripStopTable)..where((s) => s.id.equals(stop))).write(
      TripStopTableCompanion(
        doneAt: const Value(null),
        updatedAt: Value(clock()),
      ),
    );
    if (visit != null) await plans.travel.deleteVisit(visit);
  }

  /// A stop today that wasn't in the plan and hasn't been named or waved
  /// away: the newest one.
  Future<Pause?> unknownStop(String trip, {bool following = false}) async {
    final t = await plans.travel.trip(trip);
    if (t == null) return null;
    final p = await plans.plan(trip);
    final all = await plans.bookings.bookings(tripId: trip);
    final now = clock();
    final today = DateTime(now.year, now.month, now.day);
    final path = [
      for (final x in await this.path(trip))
        if (!x.at.isBefore(today)) x,
    ];
    final skipped = {
      for (final x in path)
        if (x.mark == 'skip') x.id,
    };
    final h = await hubs?.call();
    // On a train, standing still is a signal, not a stop.
    bool riding(Pause s) => all.any(
      (b) =>
          b.kind.moves &&
          !b.cancelled &&
          s.to.isAfter(b.row.startAt) &&
          s.from.isBefore(b.until),
    );
    final known = <(double, double, int)>[
      if (p != null) ...[
        (p.row.lat, p.row.lon, 250),
        if (p.row.fromLat != null) (p.row.fromLat!, p.row.fromLon!, 4000),
        for (final s in p.stops)
          if (s.lat != null && s.lon != null) (s.lat!, s.lon!, atPlaceMeters),
      ],
      for (final v in t.visits)
        if (v.lat != null && v.lon != null) (v.lat!, v.lon!, atPlaceMeters),
      for (final b in all) ...[
        if (b.row.lat != null && b.row.lon != null)
          (b.row.lat!, b.row.lon!, 400),
        if (b.kind.moves && h != null)
          for (final place in [b.row.fromPlace, b.row.toPlace])
            if (h.named(place, air: b.kind == BookingKind.flight)
                case final hub?)
              (hub.lat, hub.lon, 1200),
      ],
    ];
    return pausesOf(path, now: following ? now : null, minMinutes: 20)
        .where(
          (s) =>
              s.from.hour >= 5 &&
              s.from.hour < 22 &&
              !riding(s) &&
              !s.points.any(skipped.contains) &&
              !known.any((k) => s.metersTo(k.$1, k.$2) <= k.$3),
        )
        .lastOrNull;
  }

  Future<String> nameStop(String trip, Pause s, String name, {String? kind}) =>
      plans.travel.addVisit(
        name: name,
        fix: LocationFix(s.lat, s.lon),
        at: s.from,
        kind: kind,
        tripId: Value(trip),
      );

  Future<void> skipStop(Pause s) =>
      (db.update(db.tripPointTable)..where((p) => p.id.isIn(s.points))).write(
        TripPointTableCompanion(
          mark: const Value('skip'),
          updatedAt: Value(clock()),
        ),
      );

  /// Removes the path; places already kept stay.
  Future<void> forget(String trip) =>
      (db.delete(db.tripPointTable)..where((p) => p.tripId.equals(trip))).go();

  /// The journey's arrival as it looks now moves its wake-up with it.
  Future<void> moveWake(String trip) async {
    final t = await plans.travel.trip(trip);
    if (t == null || hubs == null) return;
    final m = tripMoment(
      t,
      bookings: await plans.bookings.bookings(tripId: trip),
      path: await path(trip),
      hubs: await hubs!(),
      now: clock(),
    );
    final soonest = m.progress?.soonest;
    if (m.phase == TripPhase.riding && soonest != null) {
      await checks.moveWake(trip, m.ride!.id, soonest);
    }
  }
}

final trailServiceProvider = Provider<TrailService>(
  (ref) => TrailService(ref.watch(databaseProvider), hubs: Hubs.load),
);

final tripPathProvider = StreamProvider.autoDispose
    .family<List<TripPointRow>, String>(
      (ref, id) => ref.watch(trailServiceProvider).watch(id),
    );

/// Following a trip: which one, and why not when it can't.
class FollowState {
  const FollowState({this.tripId, this.problem});
  final String? tripId;
  final HereProblem? problem;
}

/// Follows one trip from "Follow my trip" until it ends or is switched off.
/// It picks up again by itself the next time Ascent opens.
class TripFollow extends Notifier<FollowState> {
  static const _key = 'travel_follow';
  StreamSubscription<Fix>? _on;
  Timer? _look;
  bool _busy = false;

  @override
  FollowState build() {
    ref.onDispose(() {
      _on?.cancel();
      _look?.cancel();
    });
    final id = ref.read(sharedPreferencesProvider).getString(_key);
    if (id != null) Future.microtask(() => _begin(id, ask: false));
    return const FollowState();
  }

  Future<void> start(String trip) => _begin(trip, ask: true);

  Future<void> _begin(String trip, {required bool ask}) async {
    final s = ref.read(trailServiceProvider);
    final t = await s.plans.travel.trip(trip);
    if (!ref.mounted) return;
    if (t == null || !t.isLive(s.clock())) return stop();
    final src = ref.read(trailSourceProvider);
    final problem = await src.ready(ask: ask);
    if (!ref.mounted) return;
    if (problem != null) {
      state = FollowState(problem: problem);
      return;
    }
    await ref.read(sharedPreferencesProvider).setString(_key, trip);
    if (!ref.mounted) return;
    await _on?.cancel();
    _on = src.fixes().listen(
      (f) => take(trip, f),
      onError: (_) {
        _on?.cancel();
        _on = null;
        _look?.cancel();
        if (ref.mounted) {
          state = const FollowState(problem: HereProblem.locationOff);
        }
      },
    );
    // A phone lying still sends nothing, so a visit is looked for on its own.
    _look?.cancel();
    _look = Timer.periodic(const Duration(minutes: 3), (_) => look(trip));
    state = FollowState(tripId: trip);
  }

  @visibleForTesting
  Future<void> take(String trip, Fix f) async {
    final s = ref.read(trailServiceProvider);
    if (await s.add(trip, f)) await look(trip);
  }

  @visibleForTesting
  Future<void> look(String trip) async {
    if (_busy || !ref.mounted) return;
    final s = ref.read(trailServiceProvider);
    _busy = true;
    try {
      final t = await s.plans.travel.trip(trip);
      if (t == null || !t.isLive(s.clock())) return await stop();
      await s.settle(trip, following: true);
      await s.moveWake(trip);
    } finally {
      _busy = false;
    }
  }

  Future<void> stop() async {
    _look?.cancel();
    _look = null;
    await _on?.cancel();
    _on = null;
    if (!ref.mounted) return;
    await ref.read(sharedPreferencesProvider).remove(_key);
    if (ref.mounted) state = const FollowState();
  }
}

final tripFollowProvider = NotifierProvider<TripFollow, FollowState>(
  TripFollow.new,
);
