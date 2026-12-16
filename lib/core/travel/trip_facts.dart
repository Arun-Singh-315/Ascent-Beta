import 'nearby_finder.dart' show metersBetween;
import 'booking_service.dart' show NearbyPlace;

/// One place someone could go: from the search box, or where they start.
class PlacePick {
  const PlacePick({
    required this.name,
    required this.lat,
    required this.lon,
    this.about,
    this.photo,
    this.india = false,
    this.wide = false,
  });
  final String name;
  final String? about, photo;
  final double lat, lon;
  final bool india;

  /// A state, island or valley: places are looked for further out.
  final bool wide;
}

/// What a day there is like.
class DayWeather {
  const DayWeather({
    required this.day,
    required this.high,
    required this.low,
    required this.rain,
    this.code = 0,
    this.sunrise,
    this.sunset,
  });
  final DateTime day;
  final int high, low;

  /// Millimetres of rain.
  final double rain;
  final int code;

  /// Minutes after midnight there.
  final int? sunrise, sunset;

  Map<String, dynamic> toJson() => {
    'd': '${day.year}-${_two(day.month)}-${_two(day.day)}',
    'h': high,
    'l': low,
    'r': rain,
    'c': code,
    if (sunrise != null) 'sr': sunrise,
    if (sunset != null) 'ss': sunset,
  };
  factory DayWeather.fromJson(Map<String, dynamic> j) => DayWeather(
    day: DateTime.parse(j['d'] as String),
    high: (j['h'] as num).toInt(),
    low: (j['l'] as num).toInt(),
    rain: (j['r'] as num).toDouble(),
    code: (j['c'] as num?)?.toInt() ?? 0,
    sunrise: (j['sr'] as num?)?.toInt(),
    sunset: (j['ss'] as num?)?.toInt(),
  );
}

String _two(int n) => n.toString().padLeft(2, '0');

/// A road journey.
class Road {
  const Road(this.km, this.minutes);
  final int km, minutes;
  Map<String, dynamic> toJson() => {'k': km, 'm': minutes};
  static Road? from(dynamic j) =>
      j is Map ? Road((j['k'] as num).toInt(), (j['m'] as num).toInt()) : null;
}

/// A station or airport as the trip remembers it, with the road onwards.
class HubStop {
  const HubStop({
    required this.code,
    required this.name,
    required this.km,
    this.road,
    this.small = false,
    this.lat,
    this.lon,
  });
  final String code, name;
  final double? lat, lon;

  /// An airport with only a few flights.
  final bool small;

  /// Straight line, so always said as "about" until [road] is known.
  final int km;
  final Road? road;
  Map<String, dynamic> toJson() => {
    'c': code,
    'n': name,
    'k': km,
    if (small) 's': true,
    if (lat != null) 'la': lat,
    if (lon != null) 'lo': lon,
    if (road != null) 'r': road!.toJson(),
  };
  static HubStop? from(dynamic j) => j is Map
      ? HubStop(
          code: j['c'] as String,
          name: j['n'] as String,
          km: (j['k'] as num).toInt(),
          road: Road.from(j['r']),
          small: j['s'] == true,
          lat: (j['la'] as num?)?.toDouble(),
          lon: (j['lo'] as num?)?.toDouble(),
        )
      : null;
}

/// Everything found out about a trip's place. Any part may be missing: the
/// phone was offline or that source had no answer.
class TripFacts {
  const TripFacts({
    this.story,
    this.cover,
    this.weather = const [],
    this.lastYear = false,
    this.station,
    this.airport,
    this.fromStation,
    this.fromAirport,
    this.drive,
    this.flyKm,
    this.places = const [],
    this.missed = const {},
  });

  /// Two sentences on what the place is.
  final String? story;
  final String? cover;
  final List<DayWeather> weather;

  /// The forecast doesn't reach that far, so this is the same week last year.
  final bool lastYear;
  final HubStop? station, airport, fromStation, fromAirport;

  /// Home to there by road.
  final Road? drive;
  final int? flyKm;

  /// Best first.
  final List<NearbyPlace> places;

  /// What couldn't be looked up, to say so and try again.
  final Set<String> missed;

  /// Everything but the journey, for a new starting point.
  /// The sight with the most others a walk away: a good place to sleep near.
  NearbyPlace? get heart {
    final close = places.where((p) => p.meters < 5000).toList();
    if (close.length < 2) return close.firstOrNull;
    int around(NearbyPlace a) => close
        .where((b) => metersBetween(a.lat, a.lon, b.lat, b.lon) < 1000)
        .length;
    return close.reduce((a, b) => around(b) > around(a) ? b : a);
  }

  TripFacts withoutWay() => TripFacts(
    story: story,
    cover: cover,
    weather: weather,
    lastYear: lastYear,
    station: station,
    airport: airport,
    places: places,
  );

  DayWeather? on(DateTime day) => weather
      .where((w) => w.day.month == day.month && w.day.day == day.day)
      .firstOrNull;

  TripFacts copyWith({
    String? story,
    String? cover,
    List<DayWeather>? weather,
    bool? lastYear,
    HubStop? station,
    HubStop? airport,
    HubStop? fromStation,
    HubStop? fromAirport,
    Road? drive,
    int? flyKm,
    List<NearbyPlace>? places,
    Set<String>? missed,
  }) => TripFacts(
    story: story ?? this.story,
    cover: cover ?? this.cover,
    weather: weather ?? this.weather,
    lastYear: lastYear ?? this.lastYear,
    station: station ?? this.station,
    airport: airport ?? this.airport,
    fromStation: fromStation ?? this.fromStation,
    fromAirport: fromAirport ?? this.fromAirport,
    drive: drive ?? this.drive,
    flyKm: flyKm ?? this.flyKm,
    places: places ?? this.places,
    missed: missed ?? this.missed,
  );

  Map<String, dynamic> toJson() => {
    if (story != null) 'story': story,
    if (cover != null) 'cover': cover,
    if (weather.isNotEmpty) 'weather': [for (final w in weather) w.toJson()],
    if (lastYear) 'lastYear': true,
    if (station != null) 'station': station!.toJson(),
    if (airport != null) 'airport': airport!.toJson(),
    if (fromStation != null) 'fromStation': fromStation!.toJson(),
    if (fromAirport != null) 'fromAirport': fromAirport!.toJson(),
    if (drive != null) 'drive': drive!.toJson(),
    if (flyKm != null) 'flyKm': flyKm,
    if (places.isNotEmpty) 'places': [for (final p in places) p.toJson()],
    if (missed.isNotEmpty) 'missed': missed.toList(),
  };
  factory TripFacts.fromJson(Map<String, dynamic> j) => TripFacts(
    story: j['story'] as String?,
    cover: j['cover'] as String?,
    weather: [
      for (final w in (j['weather'] as List? ?? const []))
        DayWeather.fromJson((w as Map).cast()),
    ],
    lastYear: j['lastYear'] == true,
    station: HubStop.from(j['station']),
    airport: HubStop.from(j['airport']),
    fromStation: HubStop.from(j['fromStation']),
    fromAirport: HubStop.from(j['fromAirport']),
    drive: Road.from(j['drive']),
    flyKm: (j['flyKm'] as num?)?.toInt(),
    places: [
      for (final p in (j['places'] as List? ?? const []))
        NearbyPlace.fromJson((p as Map).cast()),
    ],
    missed: {...(j['missed'] as List? ?? const []).cast<String>()},
  );
}

/// How to get there.
enum TripWay {
  train('Train'),
  fly('Fly'),
  bus('Bus'),
  drive('Drive');

  const TripWay(this.label);
  final String label;
  static TripWay? from(String? s) =>
      values.where((w) => w.name == s).firstOrNull;
}

/// The ways that make sense for this trip, best first. Train only where
/// both ends have a station; nothing here claims a train or flight runs.
List<TripWay> waysFor(TripFacts f, {required bool india}) {
  final km = f.flyKm ?? f.drive?.km;
  final rail = india && f.station != null && f.fromStation != null;
  final air =
      f.airport != null &&
      f.fromAirport != null &&
      f.airport!.code != f.fromAirport!.code;
  // Just up the road: no station or airport in between.
  if (km != null && km < 60) return [TripWay.drive, TripWay.bus];
  final sameStation = rail && f.station!.code == f.fromStation!.code;
  final out = <TripWay, double>{};
  final d = (km ?? 500).toDouble();
  if (rail && !sameStation) {
    // Long road from the station makes a train less worth it.
    // Mostly slept through, so it costs less than its hours.
    out[TripWay.train] = 5 + d / 85 + f.station!.km / 20;
  }
  if (air && d > 250) {
    // Few flights, then a long road: worse than it looks on the map.
    out[TripWay.fly] =
        9 +
        d / 750 +
        (f.airport!.km + f.fromAirport!.km) / 35 +
        (f.airport!.small ? 7 : 0);
  }
  if (f.drive case final r? when r.minutes < 26 * 60) {
    out[TripWay.drive] = r.minutes / 60 * 1.6;
    if (r.km < 900) out[TripWay.bus] = r.minutes / 60 * 1.9 + 2;
  }
  return out.keys.toList()..sort((a, b) => out[a]!.compareTo(out[b]!));
}

/// Time in the air, rounded to ten minutes; always said as "about".
int flyMinutes(int km) => ((30 + km / 12.5) / 10).round() * 10;
