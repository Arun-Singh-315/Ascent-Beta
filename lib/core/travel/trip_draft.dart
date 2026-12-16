import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/settings_provider.dart';
import 'nearby_finder.dart' show metersBetween;
import 'trip_ask.dart';
import 'trip_facts.dart';
import 'trip_plan_service.dart';
import 'trip_scout.dart';

bool sameTown(double lat, double lon, double lat2, double lon2) =>
    metersBetween(lat, lon, lat2, lon2) < 15000;

/// A trip being put together, before it is kept.
class TripDraft {
  const TripDraft({
    required this.to,
    required this.start,
    this.from,
    this.days,
    this.startSaid = false,
    this.people = const [],
    this.facts = const TripFacts(),
    this.busy = false,
    this.tripId,
  });

  /// The trip this plan is for, when it began with a ticket.
  final String? tripId;
  final PlacePick to;
  final PlacePick? from;
  final DateTime start;

  /// The person gave the day; otherwise it's Ascent's suggestion.
  final bool startSaid;

  /// Null until said or chosen: then [length] picks a good one.
  final int? days;
  final List<String> people;
  final TripFacts facts;
  final bool busy;

  TripWay? get way => waysFor(facts, india: to.india).firstOrNull;

  /// Seeing your own town: there is no way there to plan, and no room to find.
  bool get atHome =>
      from != null && sameTown(from!.lat, from!.lon, to.lat, to.lon);
  int get length => days ?? usualDays(way, facts);
  DateTime get end => DateTime(start.year, start.month, start.day + length - 1);

  TripDraft copyWith({
    PlacePick? from,
    DateTime? start,
    bool? startSaid,
    int? days,
    List<String>? people,
    TripFacts? facts,
    bool? busy,
  }) => TripDraft(
    to: to,
    tripId: tripId,
    from: from ?? this.from,
    start: start ?? this.start,
    startSaid: startSaid ?? this.startSaid,
    days: days ?? this.days,
    people: people ?? this.people,
    facts: facts ?? this.facts,
    busy: busy ?? this.busy,
  );
}

const _homeKey = 'travel_from';

/// Where trips start: what was picked for the last trip, else the city
/// chosen for the weather. Null when neither is known.
PlacePick? travelHome(SharedPreferences prefs) {
  final s = prefs.getStringList(_homeKey);
  if (s != null && s.length == 4) {
    return PlacePick(
      name: s[0],
      lat: double.parse(s[1]),
      lon: double.parse(s[2]),
      india: s[3] == '1',
    );
  }
  final la = prefs.getDouble('weather_lat');
  final lo = prefs.getDouble('weather_lon');
  final city = prefs.getString('weather_city');
  if (la == null || lo == null || city == null) return null;
  return PlacePick(
    name: city.split(',').first,
    lat: la,
    lon: lo,
    india: la > 6 && la < 37.5 && lo > 68 && lo < 97.5,
  );
}

class TripDraftNotifier extends Notifier<TripDraft?> {
  StreamSubscription<TripFacts>? _sub;
  String? _keptAs;

  @override
  TripDraft? build() {
    ref.onDispose(() => _sub?.cancel());
    return null;
  }

  /// Places of the trip kept as [id] are still being looked up.
  bool finding(String id) => _keptAs == id && (state?.busy ?? false);

  DateTime get _today {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  /// The coming Saturday; from Friday on, the one after.
  DateTime get _saturday {
    final t = _today;
    var n = (6 - t.weekday + 7) % 7;
    if (n < 2) n += 7;
    return DateTime(t.year, t.month, t.day + n);
  }

  Future<void> begin(
    PlacePick to, {
    TripAsk? ask,
    PlacePick? from,
    String? tripId,
  }) async {
    final trip = tripId == null
        ? null
        : await ref.read(tripPlanServiceProvider).travel.trip(tripId);
    final t0 = trip?.trip.startDay, t1 = trip?.trip.endDay;
    _keptAs = null;
    state = TripDraft(
      to: to,
      tripId: trip?.id,
      from: from ?? travelHome(ref.read(sharedPreferencesProvider)),
      start: ask?.start ?? t0 ?? _saturday,
      startSaid: ask?.start != null || t0 != null,
      days:
          ask?.days ??
          (t0 == null || t1 == null
              ? null
              : DateTime.utc(t1.year, t1.month, t1.day)
                        .difference(DateTime.utc(t0.year, t0.month, t0.day))
                        .inDays +
                    1),
      people: ask?.people ?? const [],
    );
    look();
  }

  /// Looks everything up again (first time, new dates, or after no signal).
  void look({bool fresh = true}) {
    final d = state;
    if (d == null) return;
    _sub?.cancel();
    final known = fresh ? const TripFacts() : d.facts;
    state = d.copyWith(facts: known, busy: true);
    _sub = ref
        .read(tripScoutProvider)
        .scout(
          d.to,
          from: d.from,
          start: d.start,
          days: d.days ?? 5,
          known: known,
        )
        .listen((f) {
          state = state?.copyWith(facts: f);
          if (_keptAs case final id?) _late(id, f);
        }, onDone: () => state = state?.copyWith(busy: false));
  }

  /// The trip was kept while some answers were still on their way.
  void _late(String id, TripFacts f) {
    final s = ref.read(tripPlanServiceProvider);
    unawaited(() async {
      final had = await s.plan(id);
      if (had == null) return;
      await s.setFacts(id, f);
      if (had.stops.isEmpty && f.places.isNotEmpty) await s.suggestStops(id);
    }());
  }

  void setDates(DateTime start, int days) {
    final d = state;
    if (d == null) return;
    state = d.copyWith(start: start, days: days, startSaid: true);
    look(fresh: false);
  }

  Future<void> setFrom(PlacePick from) async {
    final d = state;
    if (d == null) return;
    state = d.copyWith(from: from);
    await rememberTravelHome(ref.read(sharedPreferencesProvider), from);
    look(fresh: false);
  }

  Future<String> keep() async {
    final d = state!;
    return _keptAs = await ref
        .read(tripPlanServiceProvider)
        .save(
          to: d.to,
          from: d.from,
          start: d.start,
          days: d.length,
          facts: d.facts,
          people: d.people,
          tripId: d.tripId,
        );
  }
}

Future<void> rememberTravelHome(SharedPreferences prefs, PlacePick p) =>
    prefs.setStringList(_homeKey, [
      p.name,
      '${p.lat}',
      '${p.lon}',
      p.india ? '1' : '0',
    ]);

final tripDraftProvider = NotifierProvider<TripDraftNotifier, TripDraft?>(
  TripDraftNotifier.new,
);
