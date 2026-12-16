import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart' as geo;

import 'booking_service.dart';
import 'travel_service.dart';
import 'travel_web.dart';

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
      onMap(at).then<List<NearbyPlace>?>((v) => v).catchError(_quiet),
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

  static Future<List<NearbyPlace>> _wikipedia(LocationFix at) async =>
      parseWikipedia(
        await travelJson(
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

  /// Sights on the map within 10 km, known or not.
  static Future<List<NearbyPlace>> onMap(
    LocationFix at, {
    Duration patience = const Duration(seconds: 10),
  }) async {
    final found = await travelJson(
      Uri.https('www.wikidata.org', '/w/api.php', {
        'action': 'query',
        'format': 'json',
        'generator': 'geosearch',
        'ggscoord': '${at.lat}|${at.lon}',
        'ggsradius': '10000',
        'ggslimit': '500',
        'prop': 'coordinates|entityterms|pageprops|pageimages',
        'piprop': 'thumbnail',
        'pithumbsize': '330',
        'pilimit': 'max',
        'colimit': 'max',
        'wbetterms': 'label|description',
        'wbetlanguage': 'en',
        'ppprop': 'wb-sitelinks',
      }),
      const Duration(seconds: 15),
      patience: patience,
    );
    // Many waterfalls and springs have no English name there, only one in
    // another language.
    var names = const <String, String>{};
    final bare = namelessSights(found);
    if (bare.isNotEmpty) {
      try {
        names = parseNames(
          await travelJson(
            Uri.https('www.wikidata.org', '/w/api.php', {
              'action': 'wbgetentities',
              'format': 'json',
              'ids': bare.take(40).join('|'),
              'props': 'labels',
              'languages': 'en|mul|sv|ceb|hi',
            }),
            const Duration(seconds: 12),
            patience: patience,
          ),
        );
      } catch (_) {
        // The named ones still help.
      }
    }
    final best = parseWikidata(found, at, names: names);
    if (best.isEmpty) return const [];
    // Photos only for the places shown; without them the names still help.
    // Where little is listed, they came with the first answer.
    var photos = found['query']?['pages'] as Map? ?? const {};
    try {
      if (found['continue'] != null) {
        photos =
            (await travelJson(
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
                  patience: patience,
                ))['query']?['pages']
                as Map? ??
            photos;
      }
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
        // "Building in India" says nothing.
        about:
            RegExp(
              r'^(building|structure|place) in ',
            ).hasMatch(about?.toLowerCase() ?? '')
            ? null
            : about,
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
  r'\b(temples?|mandir|shrine|waterfalls?|falls|lake|beach|fort|fortress|citadel|palace|mahal|museum|monuments?|memorial|mosque|masjid|church|cathedral|basilica|peak|gurdwara|monastery|stupa|math|matha|mutt|caves?|gardens?|park|zoo|sanctuary|viewpoint|scenic|spring|kund|mountain pass|valley|cliff|island|tomb|mausoleum|cenotaph|chhatris?|stepwell|ruins|archaeological|historic site|lighthouse|pilgrimage|market|bazaar|tourist attraction|heritage|aquarium|planetarium|castle|tower|dargah|ghat)\b',
  caseSensitive: false,
);

/// Carries one of those words but isn't a place to visit.
final _errand = RegExp(
  r'\b(hotel|hostel|resort|guest ?house|homestay|lodge|oyo|capital o|collection o|restaurant|station|filling|fuel|petroleum|bank|branch|atm|post office|school|college|university|institute|academy|hospital|clinic|trek|constituency|assembly|highway|road|street|battle|siege|fire|stampede|disaster|accident|attack|riots?|massacre|railway|airport|cemetery|species|company|district|taluk|taluka|tehsil|princely state|power station|dam project|apartments?)\b',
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
Map<String, NearbyPlace> parseWikidata(
  dynamic json,
  LocationFix at, {
  Map<String, String> names = const {},
}) {
  final pages = (json as Map)['query']?['pages'] as Map? ?? const {};
  final out = <(String, NearbyPlace, int)>[];
  for (final p in pages.values.cast<Map>()) {
    String? term(String k) =>
        ((p['entityterms'] as Map?)?[k] as List?)?.firstOrNull as String?;
    final id = p['title'] as String?;
    final name = term('label') ?? names[id];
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

/// The ones worth seeing that came without an English name.
List<String> namelessSights(dynamic json) => [
  for (final p
      in ((json as Map)['query']?['pages'] as Map? ?? const {}).values
          .cast<Map>())
    if ((p['entityterms'] as Map?)?['label'] == null && p['title'] is String)
      if (_visit(
        '',
        ((p['entityterms'] as Map?)?['description'] as List?)?.firstOrNull
            as String?,
      ))
        p['title'] as String,
];

/// A name for each, in the first language that has one, in plain letters.
Map<String, String> parseNames(dynamic json) {
  final all = (json as Map)['entities'] as Map? ?? const {};
  const plain = {
    'ā': 'a', 'ī': 'i', 'ū': 'u', 'ē': 'e', 'ō': 'o', 'ṛ': 'ri', //
    'ṭ': 't', 'ḍ': 'd', 'ṇ': 'n', 'ś': 'sh', 'ṣ': 'sh', 'ṅ': 'n',
  };
  return {
    for (final MapEntry(:key, :value) in all.entries)
      for (final l in [
        for (final k in const ['en', 'mul', 'sv', 'ceb', 'hi'])
          ?((value as Map)['labels'] as Map?)?[k]?['value'] as String?,
      ].take(1))
        key as String: l.split('').map((c) => plain[c] ?? c).join(),
  };
}

/// "Hidimba Temple" and "Hidimba Devi Temple", or "Rahala waterfalls" and
/// "Rehala Falls": one place under two spellings, close together.
bool _sameSpot(NearbyPlace a, NearbyPlace b) {
  if (metersBetween(a.lat, a.lon, b.lat, b.lon) > 1500) return false;
  List<String> words(String n) => n
      .toLowerCase()
      .replaceAll('waterfall', 'fall')
      .replaceAll(RegExp(r'falls?\b'), 'falls')
      .replaceAll(RegExp(r'\b(the|shri|sri|old|devi|ji)\b'), ' ')
      .split(RegExp(r'[^a-z0-9ऀ-ॿ]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final x = words(a.name), y = words(b.name);
  if (x.length != y.length || x.length < 2) return false;
  for (var i = 0; i < x.length; i++) {
    if (!_near(x[i], y[i])) return false;
  }
  return true;
}

/// The same word, or one letter off in a long one.
bool _near(String a, String b) {
  if (a == b) return true;
  if (a.length < 5 || b.length < 5 || (a.length - b.length).abs() > 1) {
    return false;
  }
  var i = 0;
  while (i < a.length && i < b.length && a[i] == b[i]) {
    i++;
  }
  final ra = a.substring(i), rb = b.substring(i);
  String cut(String s) => s.isEmpty ? s : s.substring(1);
  return cut(ra) == cut(rb) || cut(ra) == rb || ra == cut(rb);
}

/// One entry for each place, with a photo when any source has one; nearest
/// first, at most [most].
List<NearbyPlace> mergeNearby(List<NearbyPlace> all, {int most = 24}) {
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
          _sameSpot(o, p) ||
          (k.length > 4 &&
              metersBetween(o.lat, o.lon, p.lat, p.lon) < 150 &&
              (key(o.name).contains(k) || k.contains(key(o.name)))),
    )) {
      continue;
    }
    out.add(p);
  }
  out.sort((a, b) => a.meters.compareTo(b.meters));
  return out.take(most).toList();
}

final nearbyFinderProvider = Provider<NearbyFinder>(
  (ref) => const OnlineNearbyFinder(),
);
