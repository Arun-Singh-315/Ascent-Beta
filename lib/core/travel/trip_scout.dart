import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart' as geo;

import 'booking_service.dart';
import 'hubs.dart';
import 'nearby_finder.dart';
import 'travel_service.dart';
import 'travel_web.dart';
import 'trip_facts.dart';

/// Looks places up for planning. Online only, and only what was typed is
/// sent. Tests use a fake.
abstract class TripScout {
  /// Places matching the letters typed so far.
  Future<List<PlacePick>> suggest(String text);

  /// The place for a finished line, when no suggestion was tapped.
  Future<PlacePick?> locate(String text);

  /// A few sentences and a large photo of one sight.
  Future<(String?, String?)> story(String name, double lat, double lon);

  /// Places worth going to around [from], for "Near me".
  Future<List<PlacePick>> around(PlacePick from);

  /// Everything worth knowing about [to], growing as each answer arrives.
  Stream<TripFacts> scout(
    PlacePick to, {
    required PlacePick? from,
    required DateTime start,
    required int days,
    TripFacts known = const TripFacts(),
  });
}

class OnlineTripScout implements TripScout {
  OnlineTripScout({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;
  final _seen = <String, List<PlacePick>>{};

  static const _api = 'en.wikipedia.org';

  /// A plan can wait for its turn while the rest of it is already showing.
  static const _patience = Duration(seconds: 65);

  @override
  Future<List<PlacePick>> suggest(String text) async {
    final q = text.trim();
    if (q.length < 2) return const [];
    final key = q.toLowerCase();
    if (_seen[key] case final s?) return s;
    // Short or quick typing uses the map list alone.
    final wiki = q.length > 2 && wikiBudget.spare();
    final found = await Future.wait<dynamic>([
      if (!wiki)
        Future<dynamic>.value()
      else
        travelJson(
          Uri.https(_api, '/w/api.php', {
            'action': 'query',
            'format': 'json',
            'redirects': '1',
            'generator': 'prefixsearch',
            'gpssearch': q,
            'gpslimit': '20',
            'prop': 'coordinates|description|pageimages',
            'piprop': 'thumbnail',
            'pithumbsize': '330',
            'colimit': 'max',
            'pilimit': 'max',
          }),
          const Duration(seconds: 8),
        ).then<dynamic>((v) => v).catchError(_quiet),
      travelJson(
        Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
          'name': q,
          'count': '8',
          'language': 'en',
        }),
        const Duration(seconds: 8),
      ).then<dynamic>((v) => v).catchError(_quiet),
    ]);
    if (found.every((f) => f == null)) {
      throw const SearchOffline();
    }
    final out = rankPlaces(q, found[0], found[1]);
    // A half answer (one source down) isn't kept.
    if (found.every((f) => f != null)) _seen[key] = out;
    return out;
  }

  static dynamic _quiet(Object e) {
    debugPrint('Trip lookup: ${e.runtimeType}');
    return null;
  }

  @override
  Future<PlacePick?> locate(String text) async {
    final s = await suggest(text);
    final q = plainName(text);
    final exact = s.where((p) => plainName(p.name) == q).firstOrNull;
    if (exact != null) return exact;
    // The phone's own map forgives spelling ("manli").
    try {
      final r = await geo.Geocoding()
          .locationFromAddress(text)
          .timeout(const Duration(seconds: 8));
      if (r.isNotEmpty) {
        final at = r.first;
        final marks = await geo.Geocoding()
            .placemarkFromCoordinates(at.latitude, at.longitude)
            .timeout(const Duration(seconds: 8));
        final m = marks.firstOrNull;
        final name = [
          m?.locality,
          m?.subLocality,
          m?.administrativeArea,
        ].whereType<String>().where((x) => x.trim().isNotEmpty).firstOrNull;
        if (name != null) {
          return PlacePick(
            name: name,
            about: m?.administrativeArea,
            lat: at.latitude,
            lon: at.longitude,
            india: m?.isoCountryCode == 'IN',
          );
        }
      }
    } catch (_) {
      // Fall back to the closest suggestion.
    }
    return s.firstOrNull;
  }

  final _stories = <String, (String?, String?)>{};

  @override
  Future<(String?, String?)> story(String name, double lat, double lon) async =>
      _stories[name] ??= await _story(
        PlacePick(name: name, lat: lat, lon: lon),
        sentences: 3,
        patience: const Duration(seconds: 12),
      );

  @override
  Future<List<PlacePick>> around(PlacePick from) async {
    final p = await _places(from) ?? const <NearbyPlace>[];
    return [
      for (final x in p.take(8))
        PlacePick(
          name: x.name,
          about: x.away,
          photo: x.photo,
          lat: x.lat,
          lon: x.lon,
          india: from.india,
        ),
    ];
  }

  @override
  Stream<TripFacts> scout(
    PlacePick to, {
    required PlacePick? from,
    required DateTime start,
    required int days,
    TripFacts known = const TripFacts(),
  }) {
    var now = known.copyWith(missed: const {});
    final out = StreamController<TripFacts>();
    void say(TripFacts Function(TripFacts) f) {
      now = f(now);
      if (!out.isClosed) out.add(now);
    }

    Future<void> part(String name, Future<void> Function() work) async {
      try {
        await work();
      } catch (e) {
        debugPrint('Trip $name: ${e.runtimeType}');
        say((f) => f.copyWith(missed: {...f.missed, name}));
      }
    }

    Future<void> run() async {
      await Future.wait([
        part('way', () => _way(to, from, say)),
        part('weather', () async {
          final (list, old) = await _weather(to, start, days);
          say((f) => f.copyWith(weather: list, lastYear: old));
        }),
        part('story', () async {
          final (story, cover) = await _story(to);
          say((f) => f.copyWith(story: story, cover: cover));
        }),
        part('places', () async {
          final p = await _places(
            to,
            early: (p) => say((f) => f.copyWith(places: p)),
          );
          if (p != null) say((f) => f.copyWith(places: p));
        }),
      ]);
      await out.close();
    }

    unawaited(run());
    return out.stream;
  }

  Future<void> _way(
    PlacePick to,
    PlacePick? from,
    void Function(TripFacts Function(TripFacts)) say,
  ) async {
    final hubs = await Hubs.load();
    HubStop? stop(Hub? h, PlacePick p) => h == null
        ? null
        : HubStop(
            code: h.code,
            name: h.name,
            km: h.kmFrom(p.lat, p.lon),
            small: h.air && h.fame < 18,
            lat: h.lat,
            lon: h.lon,
          );
    final station = to.india ? hubs.station(to.lat, to.lon) : null;
    final airport = hubs.airport(to.lat, to.lon);
    say(
      (f) => f.copyWith(
        station: stop(station, to),
        airport: stop(airport, to),
        fromStation: from == null || !from.india
            ? null
            : stop(hubs.station(from.lat, from.lon), from),
        fromAirport: from == null
            ? null
            : stop(hubs.airport(from.lat, from.lon), from),
        flyKm: from == null
            ? null
            : (metersBetween(from.lat, from.lon, to.lat, to.lon) / 1000)
                  .round(),
      ),
    );
    // Roads: from home, and on from the station and the airport.
    Future<Road?> road(double la, double lo) async {
      try {
        return await _road(la, lo, to.lat, to.lon);
      } on NoRoad {
        return null;
      }
    }

    final got = await Future.wait([
      from == null ? Future.value() : road(from.lat, from.lon),
      station == null ? Future.value() : road(station.lat, station.lon),
      airport == null ? Future.value() : road(airport.lat, airport.lon),
    ]);
    HubStop? onward(HubStop? h, Road? r) => h == null
        ? null
        : HubStop(
            code: h.code,
            name: h.name,
            km: h.km,
            road: r,
            small: h.small,
            lat: h.lat,
            lon: h.lon,
          );
    say(
      (f) => f.copyWith(
        drive: got[0],
        station: onward(f.station, got[1]),
        airport: onward(f.airport, got[2]),
      ),
    );
  }

  static Future<Road> _road(
    double la1,
    double lo1,
    double la2,
    double lo2,
  ) async {
    final j =
        await travelJson(
              Uri.https(
                'router.project-osrm.org',
                '/route/v1/driving/$lo1,$la1;$lo2,$la2',
                {'overview': 'false'},
              ),
              const Duration(seconds: 12),
            )
            as Map;
    final r = (j['routes'] as List?)?.firstOrNull as Map?;
    if (r == null) throw const NoRoad();
    // Far from any road at either end: across the sea, not a drive.
    final ends = (j['waypoints'] as List? ?? const []).cast<Map>();
    if (ends.any((w) => ((w['distance'] as num?) ?? 0) > 30000)) {
      throw const NoRoad();
    }
    return roadTime(
      r['distance'] as num,
      r['duration'] as num,
      india: _inIndia(la2, lo2),
    );
  }

  Future<(List<DayWeather>, bool)> _weather(
    PlacePick to,
    DateTime start,
    int days,
  ) async {
    final n = _clock();
    final today = DateTime(n.year, n.month, n.day);
    final end = DateTime(start.year, start.month, start.day + days - 1);
    final ahead = DateTime.utc(
      end.year,
      end.month,
      end.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    final forecast = ahead <= 15 && !start.isBefore(today);
    String d(DateTime x) =>
        '${x.year}-${'${x.month}'.padLeft(2, '0')}-${'${x.day}'.padLeft(2, '0')}';
    DateTime back(DateTime x) {
      var y = x;
      // The archive runs a few days behind.
      while (!y.isBefore(today.subtract(const Duration(days: 8)))) {
        y = DateTime(y.year - 1, y.month, y.day);
      }
      return y;
    }

    final a = forecast ? start : back(start);
    final b = forecast ? end : DateTime(a.year, a.month, a.day + days - 1);
    final j =
        await travelJson(
              Uri.https(
                forecast ? 'api.open-meteo.com' : 'archive-api.open-meteo.com',
                forecast ? '/v1/forecast' : '/v1/archive',
                {
                  'latitude': '${to.lat}',
                  'longitude': '${to.lon}',
                  'daily':
                      'temperature_2m_max,temperature_2m_min,precipitation_sum,weather_code,sunrise,sunset',
                  'timezone': 'auto',
                  'start_date': d(a),
                  'end_date': d(b),
                },
              ),
              const Duration(seconds: 12),
            )
            as Map;
    return (parseWeather(j), !forecast);
  }

  Future<(String?, String?)> _story(
    PlacePick to, {
    int sentences = 2,
    Duration patience = _patience,
  }) async {
    final j =
        await travelJson(
              Uri.https(_api, '/w/api.php', {
                'action': 'query',
                'format': 'json',
                'redirects': '1',
                'generator': 'search',
                'gsrsearch':
                    'nearcoord:${to.wide ? 90 : 25}km,${to.lat},${to.lon} intitle:"${to.name.replaceAll('"', '')}"',
                'gsrlimit': '8',
                'prop': 'extracts|pageimages|coordinates',
                'exintro': '1',
                'explaintext': '1',
                'exsentences': '$sentences',
                'exlimit': 'max',
                'piprop': 'thumbnail',
                'pithumbsize': '1280',
              }),
              const Duration(seconds: 12),
              patience: patience,
            )
            as Map;
    final pages = (j['query']?['pages'] as Map? ?? const {}).values
        .cast<Map>()
        .toList();
    final want = plainName(to.name);
    int rank(Map p) {
      final t = plainName('${p['title']}'.split(',').first);
      return (t == want ? 0 : 100) +
          t.length +
          ((p['index'] as num?)?.toInt() ?? 9);
    }

    pages.sort((a, b) => rank(a).compareTo(rank(b)));
    final p = pages.firstOrNull;
    return (
      tidyStory(p?['extract'] as String?),
      p?['thumbnail']?['source'] as String?,
    );
  }

  /// [early] gets the list as soon as it's good enough to plan with, while
  /// the last photos are still on their way.
  Future<List<NearbyPlace>?> _places(
    PlacePick to, {
    void Function(List<NearbyPlace>)? early,
  }) async {
    final at = LocationFix(to.lat, to.lon);
    final km = to.wide ? 60 : 40;
    Future<T?> calm<T>(Future<T> f) =>
        f.then<T?>((v) => v).catchError((Object e) {
          debugPrint('Trip places: ${e.runtimeType}');
          return null;
        });
    final got = await Future.wait([
      calm(
        travelJson(
          Uri.https(_api, '/w/api.php', {
            'action': 'query',
            'format': 'json',
            'generator': 'search',
            'gsrsearch':
                'nearcoord:${km}km,${to.lat},${to.lon} (temple OR waterfall OR fort OR beach OR museum OR palace OR monument OR lake OR valley OR monastery)',
            // The most linked-to first: a good sign of what is famous.
            'gsrsort': 'incoming_links_desc',
            'gsrlimit': '120',
            'prop': 'coordinates|description|pageimages',
            'piprop': 'thumbnail',
            'pithumbsize': '500',
            'pilimit': 'max',
            'colimit': 'max',
          }),
          const Duration(seconds: 15),
          patience: _patience,
        ),
      ),
      calm(_voyage(to)),
      calm(_beaches(to, km)),
    ]);
    // Small towns have few pages of their own; the map knows more sights.
    final few = _pages(got[0]).length < 60;
    final near = few
        ? await calm(OnlineNearbyFinder.onMap(at, patience: _patience))
        : null;
    if (got.every((g) => g == null) && near == null) {
      throw const SearchOffline();
    }
    final best = bestPlaces(
      wide: got[0],
      beaches: got[2],
      guide: (got[1] as List<NearbyPlace>?) ?? const [],
      near: near ?? const [],
      at: at,
      name: to.name,
    );
    early?.call(best);
    return await calm(_withPhotos(best, got[0], got[2])) ?? best;
  }

  /// Beaches, asked for only where there can be a sea: the free search
  /// allows few questions a minute.
  Future<dynamic> _beaches(PlacePick to, int km) async {
    if (!to.wide) {
      final up = await travelJson(
        Uri.https('api.open-meteo.com', '/v1/elevation', {
          'latitude': '${to.lat}',
          'longitude': '${to.lon}',
        }),
        const Duration(seconds: 8),
      );
      final m = ((up as Map)['elevation'] as List?)?.firstOrNull as num?;
      if (m == null || m > 60) return null;
    }
    return travelJson(
      Uri.https(_api, '/w/api.php', {
        'action': 'query',
        'format': 'json',
        'generator': 'search',
        'gsrsearch': 'nearcoord:${km}km,${to.lat},${to.lon} intitle:beach',
        'gsrsort': 'incoming_links_desc',
        'gsrlimit': '20',
        'prop': 'coordinates|description',
        'colimit': 'max',
      }),
      const Duration(seconds: 15),
      patience: _patience,
    );
  }

  /// Photos for the places that came from the wide search without one.
  Future<List<NearbyPlace>> _withPhotos(
    List<NearbyPlace> best,
    dynamic wide,
    dynamic beaches,
  ) async {
    final titles = {
      for (final b in parseBeaches(beaches)) plainName(b.name): b.title,
      for (final p in _pages(wide))
        plainName('${p['title']}'.split(',').first): p['title'] as String,
    };
    final want = {
      for (final p in best)
        if (p.photo == null) ?titles[plainName(p.name)],
    };
    // All photos came with the first answer.
    if (want.isEmpty ||
        (wide as Map?)?['continue'] == null && parseBeaches(beaches).isEmpty) {
      return best;
    }
    final j = await travelJson(
      Uri.https(_api, '/w/api.php', {
        'action': 'query',
        'format': 'json',
        'titles': want.take(50).join('|'),
        'prop': 'pageimages',
        'piprop': 'thumbnail',
        'pithumbsize': '500',
        'pilimit': 'max',
      }),
      const Duration(seconds: 12),
      patience: _patience,
    );
    final photos = {
      for (final p in _pages(j))
        p['title'] as String: p['thumbnail']?['source'] as String?,
    };
    final out = [
      for (final p in best)
        p.photo != null
            ? p
            : NearbyPlace(
                name: p.name,
                about: p.about,
                photo: photos[titles[plainName(p.name)]],
                lat: p.lat,
                lon: p.lon,
                meters: p.meters,
              ),
    ];
    // With nothing to show, a place waits behind the ones that have a photo.
    // Waterfalls don't: rural ones are rarely pictured, and worth it.
    bool first(NearbyPlace p) =>
        p.photo != null || RegExp(r'\bfalls?\b').hasMatch(p.name.toLowerCase());
    return [...out.where(first), ...out.where((p) => !first(p))];
  }

  static Iterable<Map> _pages(dynamic j) =>
      (((j as Map?)?['query']?['pages'] as Map?) ?? const {}).values
          .cast<Map>();

  /// What travellers list as worth seeing, where the free guide has a page.
  Future<List<NearbyPlace>> _voyage(PlacePick to) async {
    final j =
        await travelJson(
              Uri.https('en.wikivoyage.org', '/w/api.php', {
                'action': 'parse',
                'format': 'json',
                'page': to.name,
                'prop': 'wikitext',
                'redirects': '1',
              }),
              const Duration(seconds: 12),
              patience: _patience,
            )
            as Map;
    final text = j['parse']?['wikitext']?['*'] as String?;
    return text == null
        ? const []
        : parseGuide(text, LocationFix(to.lat, to.lon));
  }
}

class NoRoad implements Exception {
  const NoRoad();
}

/// The map assumes an empty road; real ones are slower, and in India a long
/// drive keeps about 50 km an hour (75 on the few fast ones).
@visibleForTesting
Road roadTime(num meters, num seconds, {required bool india}) {
  final km = meters / 1000, min = seconds / 60;
  return Road(
    km.round(),
    (india ? math.max(min * 1.4, km / 75 * 60) : min * 1.15).round(),
  );
}

/// No source answered: most likely no signal.
class SearchOffline implements Exception {
  const SearchOffline();
}

/// A name without accents, marks or case, to compare spellings.
String plainName(String s) {
  const from = 'āáàâãäåēéèêëīíìîïōóòôõöūúùûüñçṣśšṭḍṇṛḷḥṃ';
  const to = 'aaaaaaaeeeeeiiiiioooooouuuuuncssstdnrlhm';
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = from.indexOf(c);
    b.write(i < 0 ? c : to[i]);
  }
  return b.toString().replaceAll(RegExp(r'[^a-z0-9ऀ-ॿ]+'), ' ').trim();
}

final _notAPlace = RegExp(
  r'\b(constituency|railway|(?<!hill )station|airport|university|college|school|institute|hospital|company|film|disaster|riots?|highway|bus stand|hotel|resort|telescope|golf|medical|military operation|battle|earthquake|stadium|power plant|newspaper|club|bombings?|attack|metro line|former state)\b',
  caseSensitive: false,
);
final _wideWord = RegExp(
  r'^(?:the |a |an |large |smallest |indonesian |indian )*(?:\w+ ){0,2}?(?:state|island|valley|region|district|desert|country|province|union territory|archipelago|salt marsh|river valley|area)\b',
  caseSensitive: false,
);

/// Both answers as one short list: the exact name first, India and places
/// with photos ahead of namesakes.
@visibleForTesting
List<PlacePick> rankPlaces(String typed, dynamic wiki, dynamic map) {
  final q = plainName(typed);
  final rows = <({PlacePick pick, double score, double people})>[];
  final query = (wiki as Map?)?['query'] as Map? ?? const {};
  final renamed = {
    for (final r in (query['redirects'] as List? ?? const []).cast<Map>())
      r['to'] as String: r['from'] as String,
  };
  double name(String n) {
    final p = plainName(n);
    return p == q
        ? 100
        : p.startsWith(q)
        ? 40
        : 0;
  }

  for (final p in (query['pages'] as Map? ?? const {}).values.cast<Map>()) {
    final c = (p['coordinates'] as List?)?.firstOrNull as Map?;
    final title = p['title'] as String?;
    if (c == null || title == null) continue;
    final about = p['description'] as String? ?? '';
    if (_notAPlace.hasMatch('$title. $about')) continue;
    var label = title.split(',').first.replaceAll(RegExp(r' \(.*\)$'), '');
    // "Coorg" was typed; the page is called "Kodagu district".
    final from = renamed[title];
    // Only when the page's own name doesn't already hold what was typed.
    if (from != null &&
        name(from) > name(label) &&
        !plainName(title).contains(q)) {
      label = from.split(',').first;
    }
    final la = (c['lat'] as num).toDouble(), lo = (c['lon'] as num).toDouble();
    final photo = p['thumbnail']?['source'] as String?;
    final india = RegExp(r'\bIndian?\b').hasMatch(about);
    final district = RegExp(r'district|taluk|tehsil').hasMatch(title);
    rows.add((
      pick: PlacePick(
        name: label,
        about: about.isEmpty ? null : about,
        photo: photo,
        lat: la,
        lon: lo,
        india: india || _inIndia(la, lo),
        wide: _wideWord.hasMatch(about.split(RegExp(' (?:in|of) ')).first),
      ),
      score:
          name(label) +
          (india ? 30 : 0) +
          (photo == null ? 0 : 30) -
          ((p['index'] as num?)?.toDouble() ?? 10) * 1.5 -
          (district && label == title ? 25 : 0),
      people: 0,
    ));
  }
  for (final m
      in ((map as Map?)?['results'] as List? ?? const []).cast<Map>()) {
    final code = '${m['feature_code']}';
    if (!RegExp(r'^(PPL|ISL|ADM1|PCL)').hasMatch(code)) continue;
    final la = (m['latitude'] as num).toDouble();
    final lo = (m['longitude'] as num).toDouble();
    final label = m['name'] as String;
    final people = (m['population'] as num?)?.toDouble() ?? 0;
    final india = m['country_code'] == 'IN';
    final i = rows.indexWhere(
      (r) =>
          metersBetween(r.pick.lat, r.pick.lon, la, lo) < 60000 &&
          plainName(r.pick.name).split(' ').first ==
              plainName(label).split(' ').first,
    );
    final size = people > 0 ? math.log(people) / math.ln10 * 5 : 0.0;
    if (i >= 0) {
      rows[i] = (
        pick: rows[i].pick,
        score: rows[i].score + size,
        people: math.max(rows[i].people, people),
      );
      continue;
    }
    rows.add((
      pick: PlacePick(
        name: label,
        about: {
          m['admin1'],
          m['country'],
        }.whereType<String>().where((x) => x != label).join(', '),
        lat: la,
        lon: lo,
        india: india,
        wide: code == 'ISL' || code == 'ADM1',
      ),
      // The map knows other spellings: Udhagamandalam for "ooty".
      score: math.max(name(label), 12) + (india ? 30 : 0) + size,
      people: people,
    ));
  }
  // A city hides the hamlets that share its name; "Goa, Philippines" still
  // finds that one.
  for (final big in [...rows].where((r) => r.people >= 50000)) {
    rows.removeWhere(
      (r) =>
          r.pick.photo == null &&
          r.people < big.people / 50 &&
          plainName(r.pick.name) == plainName(big.pick.name),
    );
  }
  rows.sort((a, b) => b.score.compareTo(a.score));
  final out = <PlacePick>[];
  for (final r in rows) {
    final twin = out.any(
      (o) =>
          plainName(o.name) == plainName(r.pick.name) &&
          // Two rows that read the same can't be told apart.
          (o.about == r.pick.about ||
              metersBetween(o.lat, o.lon, r.pick.lat, r.pick.lon) < 60000),
    );
    if (!twin) out.add(r.pick);
  }
  return out.take(6).toList();
}

/// Roughly; only used when the description doesn't say.
bool _inIndia(double la, double lo) =>
    la > 8 && la < 30 && lo > 70 && lo < 88 && !(la > 26.4 && lo > 80.1);

@visibleForTesting
List<DayWeather> parseWeather(Map j) {
  final d = j['daily'] as Map? ?? const {};
  final days = (d['time'] as List? ?? const []).cast<String>();
  int? clock(String k, int i) {
    final s = (d[k] as List?)?.elementAtOrNull(i) as String?;
    final t = s == null ? null : DateTime.tryParse(s);
    return t == null ? null : t.hour * 60 + t.minute;
  }

  num? at(String k, int i) => (d[k] as List?)?.elementAtOrNull(i) as num?;
  return [
    for (final (i, day) in days.indexed)
      if (at('temperature_2m_max', i) case final high?)
        DayWeather(
          day: DateTime.parse(day),
          high: high.round(),
          low: (at('temperature_2m_min', i) ?? high).round(),
          rain: (at('precipitation_sum', i) ?? 0).toDouble(),
          code: (at('weather_code', i) ?? 0).toInt(),
          sunrise: clock('sunrise', i),
          sunset: clock('sunset', i),
        ),
  ];
}

/// The first sentences without the pronunciation in brackets.
@visibleForTesting
String? tidyStory(String? s) {
  if (s == null) return null;
  var t = s;
  // Innermost brackets first, so nested ones go too.
  for (var i = 0; i < 4; i++) {
    t = t.replaceAll(RegExp(r'\s*[(\[][^()\[\]]*[)\]]'), '');
  }
  t = t
      .replaceAllMapped(RegExp(r'\s+([,.;])'), (m) => m[1]!)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return t.length < 20 ? null : t;
}

/// "See" and "Do" entries of a Wikivoyage page that say where they are.
@visibleForTesting
List<NearbyPlace> parseGuide(String text, LocationFix at) {
  final out = <NearbyPlace>[];
  for (final m in RegExp(
    r'\{\{\s*(?:see|do)\b((?:[^{}]|\{\{[^{}]*\}\})*)\}\}',
    caseSensitive: false,
  ).allMatches(text)) {
    String? field(String k) {
      final v = RegExp(
        '\\|\\s*$k\\s*=\\s*([^|\\n]*)',
      ).firstMatch(m[1]!)?.group(1)?.trim();
      return v == null || v.isEmpty ? null : v;
    }

    final name = field('name')?.replaceAll(RegExp(r"[\[\]']{2,}"), '');
    final la = double.tryParse(field('lat') ?? '');
    final lo = double.tryParse(field('long') ?? '');
    if (name == null || la == null || lo == null) continue;
    final far = metersBetween(at.lat, at.lon, la, lo);
    // Another town of the same name, or a day's journey away.
    if (far > 70000) continue;
    final image = field('image');
    out.add(
      NearbyPlace(
        name: name.split('|').last.trim(),
        photo: image == null
            ? null
            : 'https://commons.wikimedia.org/wiki/Special:FilePath/${Uri.encodeComponent(image.replaceFirst(RegExp('^(File|Image):'), ''))}?width=500',
        lat: la,
        lon: lo,
        meters: far,
      ),
    );
  }
  return out;
}

/// One list, best first: what guides name, what is famous, what has
/// a photo, and not too far.
@visibleForTesting
List<NearbyPlace> bestPlaces({
  required dynamic wide,
  dynamic beaches,
  required List<NearbyPlace> guide,
  required List<NearbyPlace> near,
  required LocationFix at,
  required String name,
}) {
  // Its place in the fame order: 1 is the best known.
  final fame = {
    for (final p in OnlineTripScout._pages(wide))
      plainName('${p['title']}'.split(',').first):
          (p['index'] as num?)?.toDouble() ?? 100,
    for (final (i, b) in parseBeaches(beaches).indexed)
      plainName(b.name): i + 2.0,
  };
  final far = wide == null ? const <NearbyPlace>[] : parseWikipedia(wide, at);
  final listed = {for (final g in guide) plainName(g.name)};
  final town = plainName(name);
  final all = mergeNearby([
    for (final b in parseBeaches(beaches))
      NearbyPlace(
        name: b.name,
        about: 'Beach',
        lat: b.lat,
        lon: b.lon,
        meters: metersBetween(at.lat, at.lon, b.lat, b.lon),
      ),
    ...far,
    ...near,
    ...guide,
  ], most: 90).where((p) => plainName(p.name) != town).toList();
  // Merging keeps one name of two; carry the guide's mark by position too.
  bool named(NearbyPlace p) =>
      listed.contains(plainName(p.name)) ||
      guide.any((g) => metersBetween(g.lat, g.lon, p.lat, p.lon) < 120);
  double score(NearbyPlace p) {
    final known = fame[plainName(p.name)];
    // The famous are worth a drive; the rest should be close.
    final famous = known == null
        ? 0.0
        : 4.2 - math.log(known) / math.ln10 * 1.5;
    return (named(p) ? 2.2 : 0) +
        // Photos for the famous come later, so they aren't marked down.
        (p.photo == null && known == null ? 0 : 1.4) +
        (RegExp('world heritage', caseSensitive: false).hasMatch(p.about ?? '')
            ? 1.5
            : 0) +
        famous -
        p.meters / (famous > 2.5 ? 40000 : 16000);
  }

  final s = {for (final p in all) p: score(p)};
  // A mix: each fort after the first makes the next fort count for less.
  final kinds = <int, int>{};
  final out = <NearbyPlace>[];
  while (out.length < 24 && all.isNotEmpty) {
    double now(NearbyPlace p) => s[p]! - (kinds[_kindOf(p)] ?? 0) * .6;
    final best = all.reduce((a, b) => now(b) > now(a) ? b : a);
    all.remove(best);
    out.add(best);
    final k = _kindOf(best);
    if (k >= 0) kinds[k] = (kinds[k] ?? 0) + 1;
  }
  return out;
}

final _kinds = [
  RegExp(r'\bfort|fortress|palace|castle|mahal'),
  RegExp(r'temple|mandir|gurdwara|monastery|gompa'),
  RegExp(r'church|basilica|cathedral|convent|chapel'),
  RegExp(r'mosque|masjid|tomb|dargah'),
  RegExp(r'museum|gallery'),
  RegExp(r'beach'),
  RegExp(r'falls'),
];

int _kindOf(NearbyPlace p) {
  final t = '${p.name} ${p.about ?? ''}'.toLowerCase();
  return _kinds.indexWhere((k) => k.hasMatch(t));
}

/// Beaches are often written up under their village ("Calangute"). The
/// search matched "Calangute Beach", so that is what it's called here.
@visibleForTesting
List<({String name, String title, double lat, double lon})> parseBeaches(
  dynamic json,
) {
  final pages = OnlineTripScout._pages(json).toList()
    ..sort(
      (a, b) =>
          ((a['index'] as num?) ?? 99).compareTo((b['index'] as num?) ?? 99),
    );
  return [
    for (final p in pages)
      if ((p['coordinates'] as List?)?.firstOrNull case final Map c?)
        if (RegExp(
          r'beach|village|town|neighbou?rhood|place|locality|suburb',
          caseSensitive: false,
        ).hasMatch('${p['title']} ${p['description'] ?? ''}'))
          (
            name: switch ('${p['title']}'.split(',').first) {
              final n when n.toLowerCase().contains('beach') => n,
              final n => '$n Beach',
            },
            title: p['title'] as String,
            lat: (c['lat'] as num).toDouble(),
            lon: (c['lon'] as num).toDouble(),
          ),
  ];
}

final tripScoutProvider = Provider<TripScout>((ref) => OnlineTripScout());
