import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'nourish_models.dart';

const _memoryKey = 'ascent_nourish_item_memory_v1';

/// Remembers a user's custom nourishment items (`title → category + fluidMl`)
/// locally so typing `"ABC juice"` once auto-fills Juice + 250 ml next time.
class NourishItemMemory {
  const NourishItemMemory(this.category, {this.fluidMl});
  final NourishCategory category;
  final int? fluidMl;

  static String _norm(String raw) =>
      raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static Future<NourishItemMemory?> lookup(String title) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = jsonDecode(prefs.getString(_memoryKey) ?? '{}') as Map;
      final hit = map[_norm(title)];
      if (hit is! Map) return null;
      return NourishItemMemory(
        NourishCategory.from('${hit['c'] ?? 'fruit'}'),
        fluidMl: hit['m'] is num ? (hit['m'] as num).toInt() : null,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> remember({
    required String title,
    required NourishCategory category,
    int? fluidMl,
  }) async {
    final key = _norm(title);
    if (key.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final map = Map<String, dynamic>.from(
        jsonDecode(prefs.getString(_memoryKey) ?? '{}') as Map,
      );
      map[key] = {
        'c': category.name,
        if (fluidMl != null && fluidMl > 0) 'm': fluidMl,
      };
      // Keep bounded cleanly.
      if (map.length > 100) {
        final drop = map.keys.take(map.length - 100).toList();
        for (final k in drop) {
          map.remove(k);
        }
      }
      await prefs.setString(_memoryKey, jsonEncode(map));
    } catch (_) {}
  }
}
