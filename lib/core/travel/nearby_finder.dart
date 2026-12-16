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
      _wikipedia(at).then<List<NearbyPlace>?>((v) => v).catchError(_quiet),
      _wikidata(at).then<List<NearbyPlace>?>((v) => v).catchError(_quiet),
    ]);
    if (found.every((f) => f == null)) {
      throw const SocketException('No answer from the maps');
    }
    return (at: at, places: mergeNearby([for (final f in found) ...?f]));
  }

  static List<NearbyPlace>? _quiet(Object e) {
    debugPrint(
      'Nearby places: ${e.runtimeType} ${e is HttpException ? e.message : ''}',
    );
    return null;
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

  static Future<dynamic> _json(
    Uri uri,
    Duration limit, {
    bool again = true,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..userAgent = 'AscentTravel/1.0';
    try {
      final res = await (await client.getUrl(uri)).close().timeout(limit);
      // Busy: wait as long as it asks (up to 10 s), then try once more.
      if (res.statusCode == 429 && again) {
        final wait = int.tryParse(res.headers.value('retry-after') ?? '') ?? 4;
        if (wait <= 10) {
          await Future<void>.delayed(Duration(seconds: wait.clamp(1, 10)));
          return await _json(uri, limit, again: false);
        }
      }
      if (res.statusCode != 200) {
        throw HttpException('${res.statusCode}', uri: uri);
      }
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

  static Future<List<NearbyPlace>> _wikidata(LocationFix at) async {
    final best = parseWikidata(
      await _json(
        Uri.https('www.wikidata.org', '/w/api.php', {
          'action': 'query',
          'format': 'json',
          'generator': 'geosearch',
          'ggscoord': '${at.lat}|${at.lon}',
          'ggsradius': '10000',
          'ggslimit': '500',
          'prop': 'coordinates|entityterms|pageprops',
          'colimit': 'max',
          'wbetterms': 'label|description',
          'wbetlanguage': 'en',
          'ppprop': 'wb-sitelinks',
        }),
        const Duration(seconds: 15),
      ),
      at,
    );
    if (best.isEmpty) return const [];
    // Photos only for the places shown; without them the names still help.
    Map photos = const {};
    try {
      photos =
          (await _json(
                Uri.https('www.wikidata.org', '/w/api.php', {
                  'action': 'query',
                  'format': 'json',
                  'titles': best.keys.join('|'),
                  'prop': 'pageimages',
                  'piprop': 'thumbnail',
                  'pithumbsize': '330',
                  'pilimit': 'max',
                }),
                const Duration(seconds: 12),
              ))['query']?['pages']
              as Map? ??
          const {};
    } catch (_) {}
    final byTitle = {
      for (final p in photos.values.cast<Map>())
        p['title']: p['thumbnail']?['source'] as String?,
    };
    return [
      for (final MapEntry(:key, value: p) in best.entries)
        NearbyPlace(
          name: p.name,
          about: p.about,
          photo: byTitle[key],
          lat: p.lat,
          lon: p.lon,
          meters: p.meters,
        ),
    ];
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

@visibleForTesting
List<NearbyPlace> parseWikipedia(dynamic json, LocationFix at) {
  final pages = (json as Map)['query']?['pages'] as Map? ?? const {};
  final out = <NearbyPlace>[];
  for (final p in pages.values.cast<Map>()) {
    final c = (p['coordinates'] as List?)?.firstOrNull as Map?;
    final title = p['title'] as String?;
    if (c == null || title == null) continue;
    final about = p['description'] as String?;
    if (!_visit(title, about)) continue;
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

/// What is worth a visit, by its name or short description.
final _worth = RegExp(
  r'\b(temples?|mandir|shrine|waterfalls?|falls|lake|beach|fort|fortress|citadel|palace|mahal|museum|monuments?|memorial|mosque|masjid|church|cathedral|basilica|gurdwara|monastery|stupa|math|matha|mutt|caves?|gardens?|park|zoo|sanctuary|viewpoint|scenic|spring|kund|mountain pass|valley|cliff|island|tomb|mausoleum|cenotaph|chhatris?|stepwell|ruins|archaeological|historic site|lighthouse|pilgrimage|market|bazaar|tourist attraction|heritage|aquarium|planetarium|castle|tower|dargah|ghat)\b',
  caseSensitive: false,
);

/// Carries one of those words but isn't a place to visit.
final _errand = RegExp(
  r'\b(hotel|hostel|resort|guest ?house|homestay|lodge|oyo|capital o|collection o|restaurant|station|filling|fuel|petroleum|bank|branch|atm|post office|school|college|university|institute|academy|hospital|clinic|constituency|assembly|highway|road|street|battle|siege|fire|stampede|disaster|accident|attack|riots?|massacre|railway|airport|cemetery|species|company|district|taluk|taluka|tehsil|princely state|power station|dam project|apartments?)\b',
  caseSensitive: false,
);

bool _visit(String name, String? about) {
  // "fort in Goa, India": what it is comes before where it is.
  final what = (about ?? '')
      .split(RegExp(r' (?:in|of|near|at|from|located)\b|,'))
      .first;
  final all = '$name. $what';
  return _worth.hasMatch(all) &&
      !_errand.hasMatch(all) &&
      !RegExp(
        r'\b(village|town|city|settlement|neighbou?rhood|area)$',
        caseSensitive: false,
      ).hasMatch(what);
}

/// The places worth a visit among everything near [at], by their Wikidata
/// id; the better known ones where there are many.
@visibleForTesting
Map<String, NearbyPlace> parseWikidata(dynamic json, LocationFix at) {
  final pages = (json as Map)['query']?['pages'] as Map? ?? const {};
  final out = <(String, NearbyPlace, int)>[];
  for (final p in pages.values.cast<Map>()) {
    String? term(String k) =>
        ((p['entityterms'] as Map?)?[k] as List?)?.firstOrNull as String?;
    final id = p['title'] as String?;
    final name = term('label');
    final about = term('description') ?? '';
    final c = (p['coordinates'] as List?)?.firstOrNull as Map?;
    if (id == null || name == null || c == null) continue;
    if (!_visit(name, about)) continue;
    final la = (c['lat'] as num).toDouble(), lo = (c['lon'] as num).toDouble();
    out.add((
      id,
      NearbyPlace(
        // "Karan Temple, Amarkantak": the town is known.
        name: name.split(',').first.trim(),
        about: about.isEmpty
            ? null
            : '${about[0].toUpperCase()}${about.substring(1)}',
        lat: la,
        lon: lo,
        meters: metersBetween(at.lat, at.lon, la, lo),
      ),
      int.tryParse('${p['pageprops']?['wb-sitelinks']}') ?? 0,
    ));
  }
  out.sort((a, b) {
    final c = b.$3.compareTo(a.$3);
    return c != 0 ? c : a.$2.meters.compareTo(b.$2.meters);
  });
  return {for (final x in out.take(24)) x.$1: x.$2};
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
