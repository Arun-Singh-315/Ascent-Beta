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
      _openMap(at).then<List<NearbyPlace>?>((v) => v).catchError((_) => null),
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

  static Future<dynamic> _json(Uri uri, Duration limit) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = 'AscentTravel/1.0';
    try {
      final res = await (await client.getUrl(uri)).close().timeout(limit);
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

  static Future<List<NearbyPlace>> _openMap(LocationFix at) async {
    final a = 'around:8000,${at.lat},${at.lon}';
    return parseOpenMap(
      await _json(
        Uri.https('overpass-api.de', '/api/interpreter', {
          'data':
              '[out:json][timeout:12];('
              'nwr($a)[tourism~"attraction|viewpoint|museum|zoo"][name];'
              'nwr($a)[historic][name];'
              'nwr($a)[natural~"beach|peak|waterfall"][name];'
              'nwr($a)[waterway=waterfall][name];);out center 50;',
        }),
        const Duration(seconds: 14),
      ),
      at,
    );
  }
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

@visibleForTesting
List<NearbyPlace> parseOpenMap(dynamic json, LocationFix at) {
  final out = <NearbyPlace>[];
  for (final e
      in ((json as Map)['elements'] as List? ?? const []).cast<Map>()) {
    final tags = e['tags'] as Map? ?? const {};
    final la = (e['lat'] ?? e['center']?['lat']) as num?;
    final lo = (e['lon'] ?? e['center']?['lon']) as num?;
    final name = (tags['name:en'] ?? tags['name']) as String?;
    if (la == null || lo == null || name == null) continue;
    final kind =
        (tags['waterway'] ??
                tags['natural'] ??
                (tags['historic'] == 'yes'
                    ? 'historic place'
                    : tags['historic']) ??
                tags['tourism'])
            as String?;
    out.add(
      NearbyPlace(
        name: name,
        about: kind == null
            ? null
            : '${kind[0].toUpperCase()}${kind.substring(1).replaceAll('_', ' ')}',
        lat: la.toDouble(),
        lon: lo.toDouble(),
        meters: metersBetween(at.lat, at.lon, la.toDouble(), lo.toDouble()),
      ),
    );
  }
  return out;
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
