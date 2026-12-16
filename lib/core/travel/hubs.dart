import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;

import 'nearby_finder.dart' show metersBetween;

/// A railway station or airport with its place on the map.
class Hub {
  const Hub({
    required this.code,
    required this.name,
    required this.lat,
    required this.lon,
    required this.fame,
    required this.air,
  });
  final String code, name;
  final double lat, lon;

  /// How well known it is: a rough stand-in for how many trains or flights
  /// stop there.
  final int fame;
  final bool air;

  int kmFrom(double la, double lo) =>
      (metersBetween(la, lo, lat, lon) / 1000).round();
}

/// Indian stations and the world's airports, shipped with the app so the
/// nearest one is known without signal (Wikidata, CC0).
class Hubs {
  const Hubs(this.all);
  final List<Hub> all;

  static Future<Hubs>? _loaded;
  static Future<Hubs> load() =>
      _loaded ??= rootBundle.loadString('assets/travel/hubs.json').then(parse);

  static Hubs parse(String json) => Hubs([
    for (final r in (jsonDecode(json) as List).cast<List>())
      Hub(
        air: r[0] == 'A',
        code: r[1] as String,
        name: r[2] as String,
        lat: (r[3] as num).toDouble(),
        lon: (r[4] as num).toDouble(),
        fame: (r[5] as num).toInt(),
      ),
  ]);

  /// The station people would really use: near, but a busy one a little
  /// further beats a tiny one round the corner. Null past [within] km.
  Hub? station(double lat, double lon, {int within = 220}) =>
      _best(lat, lon, within, air: false, base: 6, power: .5);

  Hub? airport(double lat, double lon, {int within = 320}) =>
      _best(lat, lon, within, air: true, base: 15, power: 1);

  /// The station (or airport) a ticket names: "Pendra Road (PND)", "PND" or
  /// "PENDRA ROAD".
  Hub? named(String? text, {bool air = false}) {
    if (text == null || text.trim().isEmpty) return null;
    final t = text.trim();
    final code = RegExp(r'\(([A-Z]{2,5})\)').firstMatch(t)?.group(1) ?? t;
    final name = t
        .replaceAll(RegExp(r'\(.*?\)'), '')
        .replaceAll(
          RegExp(r'\b(jn|junction|airport)\b', caseSensitive: false),
          '',
        )
        .trim()
        .toLowerCase();
    Hub? best;
    for (final h in all) {
      if (h.air != air) continue;
      if (h.code == code) return h;
      final n = h.name.toLowerCase();
      if (name.length < 3 || !(n == name || n.startsWith('$name '))) continue;
      if (best == null || h.fame > best.fame) best = h;
    }
    return best;
  }

  /// The station a train is passing, however small; null between stations.
  Hub? passing(double lat, double lon, {double within = 4}) {
    Hub? best;
    var least = within * 1000;
    for (final h in all) {
      if (h.air || (h.lat - lat).abs() * 111 > within) continue;
      final m = metersBetween(lat, lon, h.lat, h.lon).toDouble();
      if (m < least) {
        least = m;
        best = h;
      }
    }
    return best;
  }

  Hub? _best(
    double lat,
    double lon,
    int within, {
    required bool air,
    required int base,
    required double power,
  }) {
    Hub? best;
    var least = double.infinity;
    for (final h in all) {
      if (h.air != air) continue;
      // Cheap check first: a degree of latitude is 111 km.
      if ((h.lat - lat).abs() * 111 > within) continue;
      final km = h.kmFrom(lat, lon);
      if (km > within) continue;
      final score = (km + base) / math.pow(h.fame, power);
      if (score < least) {
        least = score.toDouble();
        best = h;
      }
    }
    return best;
  }
}
