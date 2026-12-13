import 'dart:ui';

import 'package:drift/drift.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import 'notification_service.dart';

/// Water alerts that come with Ascent closed: one interval after your last
/// drink, only while you're awake, never once the day's goal is met. They
/// are rebuilt whenever water is logged, so drinking resets the timer.
class WaterAlertSettings {
  const WaterAlertSettings({
    this.on = true,
    this.every = 90,
    this.from = 8,
    this.to = 22,
  });

  /// On unless turned off on the Water screen.
  final bool on;

  /// Minutes between alerts.
  final int every;

  /// Waking hours (start and end, 24 h).
  final int from, to;

  static const onKey = 'water_alerts_on_v1';
  static const everyKey = 'water_alerts_every_v1';
  static const fromKey = 'water_alerts_from_v1';
  static const toKey = 'water_alerts_to_v1';

  static WaterAlertSettings read(SharedPreferences p) => WaterAlertSettings(
    on: p.getBool(onKey) ?? true,
    every: (p.getInt(everyKey) ?? 90).clamp(30, 240),
    from: (p.getInt(fromKey) ?? 8).clamp(0, 23),
    to: (p.getInt(toKey) ?? 22).clamp(1, 24),
  );
}

/// When water alerts come: one [every] minutes after [lastDrink] (or the
/// start of the waking window), then every [every] minutes inside it, for
/// today (unless [drank] already meets [goal]) and tomorrow. At most
/// [max] alerts.
List<DateTime> waterSlots({
  required DateTime now,
  required WaterAlertSettings s,
  DateTime? lastDrink,
  int drank = 0,
  int goal = 2000,
  int max = 30,
}) {
  final out = <DateTime>[];
  for (var day = 0; day < 2 && out.length < max; day++) {
    final d = DateTime(now.year, now.month, now.day + day);
    if (day == 0 && goal > 0 && drank >= goal) continue;
    final start = DateTime(d.year, d.month, d.day, s.from);
    final end = DateTime(d.year, d.month, d.day, s.to);
    var t = start;
    if (day == 0) {
      final after = lastDrink != null && lastDrink.isAfter(start)
          ? lastDrink.add(Duration(minutes: s.every))
          : start;
      t = after.isAfter(now) ? after : now.add(const Duration(minutes: 1));
      if (t.isBefore(start)) t = start;
    }
    while (!t.isAfter(end) && out.length < max) {
      if (t.isAfter(now)) out.add(t);
      t = t.add(Duration(minutes: s.every));
    }
  }
  return out;
}

/// "1.3 L of 2.5 L · 5 glasses to go", or a first sip line.
String waterAlertLine(int drank, int goal) {
  String l(int ml) =>
      ml >= 1000 ? '${(ml / 1000).toStringAsFixed(1)} L' : '$ml ml';
  if (drank <= 0) return 'Start with a glass of water';
  final left = (goal - drank).clamp(0, 100000);
  final glasses = (left / 250).ceil();
  return '${l(drank)} of ${l(goal)} · '
      '$glasses ${glasses == 1 ? 'glass' : 'glasses'} to go';
}

/// The phone's water alerts, kept in step with what you drank.
class WaterAlertSync {
  WaterAlertSync(this.db, {NotificationService? service, this.clock})
    : service = service ?? NotificationService.instance;
  final AppDatabase db;
  final NotificationService service;
  final DateTime Function()? clock;

  static const base = 840000, slots = 40;

  /// One batch: unchanged alerts are left alone.
  Future<List<DateTime>> sync() => service.batch(_sync);

  Future<List<DateTime>> _sync() async {
    final now = clock?.call() ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final s = WaterAlertSettings.read(prefs);
    for (var i = 0; i < slots; i++) {
      await service.cancel(base + i);
    }
    if (!s.on) return const [];
    final today = DateTime(now.year, now.month, now.day);
    final logs =
        await (db.select(db.waterLogTable)
              ..where((w) => w.date.equals(today))
              ..orderBy([(w) => OrderingTerm.desc(w.timestamp)]))
            .get();
    final drank = logs.fold<int>(0, (n, l) => n + l.amountMl);
    final goal = await db.waterDao.watchDailyWaterGoal().first;
    final times = waterSlots(
      now: now,
      s: s,
      lastDrink: logs.isEmpty ? null : logs.first.timestamp,
      drank: drank,
      goal: goal,
      max: slots,
    );
    for (final (i, at) in times.indexed) {
      final isToday = at.day == now.day;
      await service.scheduleHydrationReminderChecked(
        id: base + i,
        scheduledAt: at,
        customMessage: isToday
            ? waterAlertLine(drank, goal)
            : 'Start the day with a glass of water',
      );
    }
    return times;
  }
}

/// A +250 ml / +500 ml tapped with Ascent closed: log it here, then
/// rebuild the alerts.
@pragma('vm:entry-point')
Future<void> logWaterWhileClosed(String actionId) async {
  DartPluginRegistrant.ensureInitialized();
  final db = AppDatabase();
  try {
    await NotificationService.instance.initialize();
    await db.waterDao.addWater(actionId == 'water_500' ? 500 : 250);
    await WaterAlertSync(db).sync();
  } finally {
    await db.close();
  }
}
