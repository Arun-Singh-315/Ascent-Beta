import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart' as geo;

import 'booking_service.dart';
import 'travel_service.dart';

/// The address couldn't be found on the map.
class PlaceNotFound implements Exception {
  const PlaceNotFound();
}

/// Finds places worth seeing around an address. Online only, asked for by
/// the person; the result is saved, so it opens without signal after that.
abstract class NearbyFinder {
  Future<({LocationFix at, List<NearbyPlace> places})> find(
    String address, {
    LocationFix? known,
  });
}

class OnlineNearbyFinder implements NearbyFinder {
  const OnlineNearbyFinder();

  @override
  Future<({LocationFix at, List<NearbyPlace> places})> find(
    String address, {
    LocationFix? known,
  }) async {
    final at = known ?? await _locate(address);
    // Two open sources; either one may be slow or down.
    final found = await Future.wait([
      _wikipedia(at).then<List<NearbyPlace>?>((v) => v).catchError((_) => null),
      _wikidata(at).then<List<NearbyPlace>?>((v) => v).catchError((_) => null),
    ]);
    if (found.every((f) => f == null)) {
      throw const SocketException('No answer from the maps');
    }
    return (at: at, places: mergeNearby([for (final f in found) ...?f]));
  }

  static Future<LocationFix> _locate(String address) async {
    // The full address first, then its last parts ("Amarkantak, MP").
    final parts = address
        .split(',')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    for (var i = 0; i < parts.length && i < 4; i++) {
      try {
        final r = await geo.Geocoding()
            .locationFromAddress(parts.sublist(i).join(', '))
            .timeout(const Duration(seconds: 8));
        if (r.isNotEmpty) {
          return LocationFix(r.first.latitude, r.first.longitude);
        }
      } on SocketException {
        rethrow;
      } catch (_) {
        // Not this wording; try a shorter one.
      }
    }
    throw const PlaceNotFound();
  }

  static Future<dynamic> _json(Uri uri, Duration limit, {String? type}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = 'AscentTravel/1.0';
    try {
      final req = await client.getUrl(uri);
      if (type != null) req.headers.set('accept', type);
      final res = await req.close().timeout(limit);
      if (res.statusCode != 200) throw HttpException('${res.statusCode}');
      return jsonDecode(
        await res.transform(utf8.decoder).join().timeout(limit),
      );
    } finally {
      client.close(force: true);
    }
  }

  static Future<List<NearbyPlace>> _wikipedia(LocationFix at) async =>
      parseWikipedia(
        await _json(
          Uri.https('en.wikipedia.org', '/w/api.php', {
            'action': 'query',
            'format': 'json',
            'generator': 'geosearch',
            'ggscoord': '${at.lat}|${at.lon}',
            'ggsradius': '10000',
            'ggslimit': '50',
            'prop': 'coordinates|description|pageimages',
            'piprop': 'thumbnail',
            'pithumbsize': '330',
            'colimit': 'max',
            'pilimit': 'max',
          }),
          const Duration(seconds: 12),
        ),
        at,
      );

  static Future<List<NearbyPlace>> _wikidata(LocationFix at) async =>
      parseWikidata(
        await _json(
          Uri.https('query.wikidata.org', '/sparql', {
            'format': 'json',
            'query':
                'SELECT ?i ?name ?type ?at ?photo ?fame WHERE { '
                'SERVICE wikibase:around { ?i wdt:P625 ?at. '
                'bd:serviceParam wikibase:center '
                '"Point(${at.lon} ${at.lat})"^^geo:wktLiteral; '
                'wikibase:radius "10". } '
                '?i wdt:P31 ?t; rdfs:label ?name; wikibase:sitelinks ?fame. '
                '?t rdfs:label ?type. '
                'FILTER(LANG(?name)="en" && LANG(?type)="en") '
                'OPTIONAL { ?i wdt:P18 ?photo } } LIMIT 800',
          }),
          const Duration(seconds: 25),
          type: 'application/sparql-results+json',
        ),
        at,
      );
}

/// Metres between two points.
int metersBetween(double la1, double lo1, double la2, double lo2) {
  double r(double d) => d * math.pi / 180;
  final h =
      math.pow(math.sin(r(la2 - la1) / 2), 2) +
      math.cos(r(la1)) *
          math.cos(r(la2)) *
          math.pow(math.sin(r(lo2 - lo1) / 2), 2);
  return (12742000 * math.asin(math.sqrt(h))).round();
}

/// Towns, offices, schools and the like: near, but not a place to visit.
final _dull = RegExp(
  r'\b(town|village|city|suburb|district|tehsil|taluka|census|constituency|state|region|country|neighbou?rhood|locality|railway|station|airport|highway|road|school|college|university|institute|hospital|company|hotel|resort|cemetery|municipal|ward|colony|division|river in|language|election|people|battle|massacre|accident|riots?)\b',
  caseSensitive: false,
);

@visibleForTesting
List<NearbyPlace> parseWikipedia(dynamic json, LocationFix at) {
  final pages = (json as Map)['query']?['pages'] as Map? ?? const {};
  final out = <NearbyPlace>[];
  for (final p in pages.values.cast<Map>()) {
    final c = (p['coordinates'] as List?)?.firstOrNull as Map?;
    final title = p['title'] as String?;
    if (c == null || title == null) continue;
    final about = p['description'] as String?;
    if (_dull.hasMatch(
      '$title ${(about ?? '').split(RegExp(r' in |,')).first}',
    )) {
      continue;
    }
    final la = (c['lat'] as num).toDouble(), lo = (c['lon'] as num).toDouble();
    out.add(
      NearbyPlace(
        name: title.split(',').first,
        about: about,
        photo: p['thumbnail']?['source'] as String?,
        lat: la,
        lon: lo,
        meters: metersBetween(at.lat, at.lon, la, lo),
      ),
    );
  }
  return out;
}

/// What is worth a visit, by its Wikidata type. Everything else near a town
/// (banks, petrol pumps, schools, hotels) is left out.
final _worth = RegExp(
  r'\b(temple|shrine|waterfall|lake|beach|fort|fortress|citadel|palace|museum|monument|memorial|mosque|church|cathedral|basilica|gurdwara|monastery|stupa|matha|cave|garden|park|zoo|sanctuary|protected area|viewpoint|scenic|spring|mountain pass|cliff|island|tomb|mausoleum|cenotaph|stepwell|ruins|archaeological|lighthouse|pilgrimage|market|bazaar|tourist attraction|heritage|aquarium|planetarium|amphitheatre|castle|tower|dargah|ghat)\b',
  caseSensitive: false,
);

@visibleForTesting
List<NearbyPlace> parseWikidata(dynamic json, LocationFix at) {
  final out = <String, (NearbyPlace, int)>{};
  for (final r
      in ((json as Map)['results']?['bindings'] as List? ?? const [])
          .cast<Map>()) {
    String? v(String k) => r[k]?['value'] as String?;
    final id = v('i'), name = v('name'), type = v('type');
    final p = RegExp(r'Point\(([-\d.]+) ([-\d.]+)\)').firstMatch(v('at') ?? '');
    if (id == null || name == null || type == null || p == null) continue;
    if (!_worth.hasMatch(type) || out.containsKey(id)) continue;
    final lo = double.parse(p.group(1)!), la = double.parse(p.group(2)!);
    final photo = v('photo');
    out[id] = (
      NearbyPlace(
        // "Karan Temple, Amarkantak": the town is known.
        name: name.split(',').first.trim(),
        about: '${type[0].toUpperCase()}${type.substring(1)}',
        photo: photo == null
            ? null
            : '${photo.replaceFirst('http://', 'https://')}?width=330',
        lat: la,
        lon: lo,
        meters: metersBetween(at.lat, at.lon, la, lo),
      ),
      int.tryParse(v('fame') ?? '') ?? 0,
    );
  }
  // Where there are many, the better known ones; a photo counts too.
  int score((NearbyPlace, int) x) => x.$2 * 2 + (x.$1.photo == null ? 0 : 3);
  final best = out.values.toList()
    ..sort((a, b) {
      final c = score(b).compareTo(score(a));
      return c != 0 ? c : a.$1.meters.compareTo(b.$1.meters);
    });
  return [for (final x in best.take(24)) x.$1];
}

/// One entry for each place, with a photo when any source has one; nearest
/// first, at most 24.
List<NearbyPlace> mergeNearby(List<NearbyPlace> all) {
  String key(String n) => n.toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9ऀ-ॿ]|\b(the|temple|mandir|shri|sri)\b'),
    '',
  );
  final out = <NearbyPlace>[];
  for (final p in [
    ...all.where((p) => p.photo != null),
    ...all.where((p) => p.photo == null),
  ]) {
    final k = key(p.name);
    if (out.any(
      (o) =>
          key(o.name) == k ||
          (k.length > 4 &&
              metersBetween(o.lat, o.lon, p.lat, p.lon) < 150 &&
              (key(o.name).contains(k) || k.contains(key(o.name)))),
    )) {
      continue;
    }
    out.add(p);
  }
  out.sort((a, b) => a.meters.compareTo(b.meters));
  return out.take(24).toList();
}

final nearbyFinderProvider = Provider<NearbyFinder>(
  (ref) => const OnlineNearbyFinder(),
);
