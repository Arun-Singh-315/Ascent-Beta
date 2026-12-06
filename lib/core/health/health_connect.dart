import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';

/// What Health Connect can do on this phone.
enum HealthStatus { available, needsInstall, unavailable }

/// What the person allowed: steps and sleep are read, water is written.
enum HealthAccess { steps, sleep, water }

/// Ascent's window onto Health Connect (`HealthBridge.kt`). Everything is
/// optional: every call fails quietly and the app works the same without it.
abstract class HealthConnect {
  Future<HealthStatus> status();
  Future<Set<HealthAccess>> granted();

  /// Shows Health Connect's own permission screen; returns what was given.
  Future<Set<HealthAccess>> request();

  /// Steps per day ("2026-12-06" → 5400) for the days in [from, to).
  Future<Map<String, int>> stepsByDay(DateTime from, DateTime to);

  /// Sleep sessions overlapping [from, to).
  Future<List<(DateTime, DateTime)>> sleep(DateTime from, DateTime to);
  Future<void> writeWater(List<WaterLog> logs);
  Future<void> deleteWater(List<int> logIds);

  /// Health Connect's settings, or its store page when it's missing.
  Future<void> open();
  Future<void> revoke();
}

Set<HealthAccess> _access(List<Object?>? names) => {
  for (final n in names ?? const [])
    ...HealthAccess.values.where((a) => a.name == n),
};

class DeviceHealthConnect implements HealthConnect {
  const DeviceHealthConnect();
  static const _ch = MethodChannel('ascent/health');
  static bool get _android => !kIsWeb && Platform.isAndroid;

  @override
  Future<HealthStatus> status() async {
    if (!_android) return HealthStatus.unavailable;
    try {
      final s = await _ch.invokeMethod<String>('status');
      return HealthStatus.values.asNameMap()[s] ?? HealthStatus.unavailable;
    } catch (_) {
      return HealthStatus.unavailable;
    }
  }

  @override
  Future<Set<HealthAccess>> granted() async {
    if (!_android) return {};
    try {
      return _access(await _ch.invokeListMethod<Object?>('granted'));
    } catch (_) {
      return {};
    }
  }

  @override
  Future<Set<HealthAccess>> request() async {
    if (!_android) return {};
    try {
      return _access(await _ch.invokeListMethod<Object?>('request'));
    } catch (_) {
      return {};
    }
  }

  @override
  Future<Map<String, int>> stepsByDay(DateTime from, DateTime to) async {
    final raw = await _ch.invokeMapMethod<String, Object?>('steps', {
      'from': from.millisecondsSinceEpoch,
      'to': to.millisecondsSinceEpoch,
    });
    return {
      for (final e in (raw ?? const {}).entries)
        e.key: (e.value as num?)?.toInt() ?? 0,
    };
  }

  @override
  Future<List<(DateTime, DateTime)>> sleep(DateTime from, DateTime to) async {
    final raw = await _ch.invokeListMethod<Object?>('sleep', {
      'from': from.millisecondsSinceEpoch,
      'to': to.millisecondsSinceEpoch,
    });
    return [
      for (final r in raw ?? const [])
        if (r is List && r.length == 2)
          (
            DateTime.fromMillisecondsSinceEpoch((r[0] as num).toInt()),
            DateTime.fromMillisecondsSinceEpoch((r[1] as num).toInt()),
          ),
    ];
  }

  @override
  Future<void> writeWater(List<WaterLog> logs) =>
      _ch.invokeMethod('writeWater', {
        'logs': [
          for (final l in logs)
            {
              'id': l.id,
              'ml': l.amountMl,
              'at': l.timestamp.millisecondsSinceEpoch,
            },
        ],
      });

  @override
  Future<void> deleteWater(List<int> logIds) =>
      _ch.invokeMethod('deleteWater', {'ids': logIds});

  @override
  Future<void> open() async {
    if (_android) await _ch.invokeMethod('open');
  }

  @override
  Future<void> revoke() async {
    if (_android) await _ch.invokeMethod('revoke');
  }
}

/// Whether the person turned Health Connect on in Ascent.
const healthOnKey = 'health_connect_on_v1';

/// Water log ids already written to Health Connect.
const healthWaterKey = 'health_water_v1';

/// "7 h 20 min", "45 min".
String sleepText(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60, m = minutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

/// Minutes asleep in [from, to), with overlapping sessions counted once.
int sleepMinutes(
  List<(DateTime, DateTime)> sessions,
  DateTime from,
  DateTime to,
) {
  final parts = [
    for (final (s, e) in sessions)
      if (e.isAfter(from) && s.isBefore(to))
        (s.isBefore(from) ? from : s, e.isAfter(to) ? to : e),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  var total = Duration.zero;
  DateTime? start, end;
  for (final (s, e) in parts) {
    if (end == null || s.isAfter(end)) {
      if (start != null) total += end!.difference(start);
      start = s;
      end = e;
    } else if (e.isAfter(end)) {
      end = e;
    }
  }
  if (start != null) total += end!.difference(start);
  return total.inMinutes;
}

/// The night that ended this morning: 6 pm yesterday to 2 pm today.
(DateTime, DateTime) lastNight(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return (
    DateTime(today.year, today.month, today.day - 1, 18),
    DateTime(today.year, today.month, today.day, 14),
  );
}

/// Sleep minutes credited to each night in [from, to): a night belongs to
/// the day it ends on (6 pm the day before to 2 pm that day).
List<int> sleepByNight(
  List<(DateTime, DateTime)> sessions,
  DateTime from,
  int days,
) => [
  for (var i = 0; i < days; i++)
    () {
      final (a, b) = lastNight(DateTime(from.year, from.month, from.day + i));
      return sleepMinutes(sessions, a, b);
    }(),
];

/// Keeps Health Connect's water in step with Ascent's: logs from the last
/// 7 days are written once, and logs deleted here are deleted there too
/// (CLAUDE.md §2.10). Runs one at a time; does nothing when turned off.
class HealthWaterSync {
  HealthWaterSync(
    this.db,
    this.health,
    this.prefs, {
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final HealthConnect health;
  final SharedPreferences prefs;
  final DateTime Function() clock;
  static Future<void>? _running;

  Future<void> sync() async {
    while (_running != null) {
      await _running;
    }
    final run = _sync();
    _running = run;
    try {
      await run;
    } finally {
      _running = null;
    }
  }

  Set<int> _written() {
    try {
      return {
        for (final v
            in jsonDecode(prefs.getString(healthWaterKey) ?? '[]') as List)
          (v as num).toInt(),
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _sync() async {
    if (prefs.getBool(healthOnKey) != true) return;
    if (!(await health.granted()).contains(HealthAccess.water)) return;
    final now = clock();
    final since = DateTime(now.year, now.month, now.day - 6);
    final logs = await (db.select(
      db.waterLogTable,
    )..where((l) => l.timestamp.isBiggerOrEqualValue(since))).get();
    final local = {for (final l in logs) l.id};
    final written = _written();
    final add = [
      for (final l in logs)
        if (!written.contains(l.id)) l,
    ];
    final gone = [
      for (final id in written)
        if (!local.contains(id)) id,
    ];
    if (add.isEmpty && gone.isEmpty) return;
    try {
      await health.writeWater(add);
      await health.deleteWater(gone);
    } catch (_) {
      return; // Try again next time; nothing is marked written.
    }
    await prefs.setString(healthWaterKey, jsonEncode(local.toList()..sort()));
  }
}
