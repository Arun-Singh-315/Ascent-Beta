import 'dart:ui';

import 'package:drift/drift.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../occurrences/occurrence.dart';
import 'notification_channels.dart';
import 'notification_copy.dart';
import 'notification_policy.dart';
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
/// today (unless [drank] already meets [goal]) and tomorrow. An alert that
/// already came ([lastAlert]) also starts the wait again, so opening the app
/// late never brings a second one at once. At most [max] alerts.
List<DateTime> waterSlots({
  required DateTime now,
  required WaterAlertSettings s,
  DateTime? lastDrink,
  DateTime? lastAlert,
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
      var after = start;
      for (final last in [lastDrink, lastAlert]) {
        final next = last?.add(Duration(minutes: s.every));
        if (next != null && last!.isAfter(start) && next.isAfter(after)) {
          after = next;
        }
      }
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

/// [slots] moved clear of anything else due then ([busy]), so water never
/// lands on top of a medicine or a reminder, and kept out of [quiet] hours.
List<DateTime> clearWaterSlots(
  List<DateTime> slots,
  List<DateTime> busy,
  QuietHours quiet,
) {
  final others = [...busy]..sort();
  final out = <DateTime>[];
  for (var t in slots) {
    final day = t.day;
    for (final b in others) {
      if (t.difference(b).abs() <= notifyMoment) {
        t = b.add(notifyMoment + const Duration(minutes: 1));
      }
    }
    if (t.day == day && !quiet.covers(t)) out.add(t);
  }
  return out;
}

/// [room] of [slots]: the next one, then the rest spread evenly over the
/// day.
List<DateTime> spreadSlots(List<DateTime> slots, int room) {
  if (room <= 0) return const [];
  if (slots.length <= room) return slots;
  if (room == 1) return [slots.first];
  return [
    for (var i = 0; i < room; i++)
      slots[(i * (slots.length - 1) / (room - 1)).round()],
  ];
}

/// "Water · 1.3 of 2.5 L" and the glasses left.
NotificationCopy waterCopy(int drank, int goal) {
  String l(int ml) => (ml / 1000).toStringAsFixed(1);
  final glasses = ((goal - drank).clamp(0, 100000) / 250).ceil();
  return notificationCopyFor(NotifyKind.water, [
    NotifyItem(
      'Water',
      detail: '${drank <= 0 ? '0' : l(drank)} of ${l(goal)} L',
      note: '$glasses ${glasses == 1 ? 'glass' : 'glasses'} to go',
    ),
  ]);
}

/// The phone's water alerts, kept in step with what you drank.
class WaterAlertSync {
  WaterAlertSync(this.db, {NotificationService? service, this.clock})
    : service = service ?? NotificationService.instance;
  final AppDatabase db;
  final NotificationService service;
  final DateTime Function()? clock;

  static const base = 840000, maxSlots = 16;
  static const _source = 'water';
  static bool _running = false;
  static bool _queued = false;

  /// One batch: unchanged alerts are left alone. Single-flight coalesces
  /// rapid `+250 ml` taps so AlarmManager isn't hammered.
  Future<List<DateTime>> sync() async {
    if (_running) {
      _queued = true;
      return const [];
    }
    _running = true;
    try {
      return await service.batch(_sync);
    } finally {
      _running = false;
      if (_queued) {
        _queued = false;
        await sync();
      }
    }
  }

  Future<List<DateTime>> _sync() async {
    final now = clock?.call() ?? DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final s = WaterAlertSettings.read(prefs);
    for (var i = 0; i < maxSlots; i++) {
      await service.cancel(base + i);
    }
    if (!s.on) {
      await (await NotifyBudget.open(now)).plan(_source, const []);
      return const [];
    }
    final today = DateTime(now.year, now.month, now.day);
    final logs =
        await (db.select(db.waterLogTable)
              ..where((w) => w.date.equals(today))
              ..orderBy([(w) => OrderingTerm.desc(w.timestamp)]))
            .get();
    final drank = logs.fold<int>(0, (n, l) => n + l.amountMl);
    final goal = await db.waterDao.watchDailyWaterGoal().first;
    final budget = await NotifyBudget.open(now);
    final sent = budget.sent(_source);
    final slots = waterSlots(
      now: now,
      s: s,
      lastDrink: logs.isEmpty ? null : logs.first.timestamp,
      lastAlert: sent.lastOrNull,
      drank: drank,
      goal: goal,
      max: maxSlots,
    );
    final clear = clearWaterSlots(slots, [
      ...budget.others(_source),
      ...await _busy(today),
    ], QuietHours.read(prefs));
    // Water takes what the day's limit leaves after plans and follow-ups.
    final times = [
      for (final day in [today, DateTime(now.year, now.month, now.day + 1)])
        ...spreadSlots([
          for (final t in clear)
            if (t.day == day.day) t,
        ], budget.left(_source, day)),
    ];
    await budget.plan(_source, times);
    for (final (i, at) in times.indexed) {
      final isToday = at.day == now.day;
      await service.scheduleNotice(
        id: base + i,
        at: at,
        copy: waterCopy(isToday ? drank : 0, goal),
        channel: NotifyChannel.water,
        payload: '/hydration',
        exact: true,
        actions: const [
          AndroidNotificationAction('water_250', '+250 ml'),
          AndroidNotificationAction('water_500', '+500 ml'),
        ],
      );
    }
    return times;
  }

  /// When a medicine or a reminder comes, today and tomorrow.
  Future<List<DateTime>> _busy(DateTime today) async {
    final until = DateTime(today.year, today.month, today.day + 2);
    final reminders =
        await (db.select(db.reminderTable)..where(
              (r) =>
                  r.isActive.equals(true) &
                  r.scheduledAt.isBetweenValues(today, until),
            ))
            .get();
    final fmt = DateFormat('yyyy-MM-dd');
    final logs =
        await (db.select(db.medicineLogTable)..where(
              (l) =>
                  l.isTaken.equals(false) &
                  l.dateStr.isBetweenValues(
                    fmt.format(today),
                    fmt.format(until),
                  ),
            ))
            .get();
    final meds = {
      for (final m in await db.select(db.medicineTable).get()) m.id: m,
    };
    return [
      for (final r in reminders) r.scheduledAt,
      for (final o in doseOccurrences(logs, meds))
        if (o.open && !o.skipped) o.alertAt,
    ];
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
