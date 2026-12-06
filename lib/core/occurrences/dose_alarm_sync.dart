import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../notifications/notification_service.dart';
import 'occurrence.dart';

/// Keeps the phone's dose alarms in step with `medicine_logs`, the only dose
/// record. Each open dose in the coming week gets one alarm (at its snooze
/// time if snoozed); taken, skipped or stopped doses lose theirs.
///
/// What the phone actually has pending is the truth, so a cancel-all (e.g.
/// after a restore) is repaired on the next run.
class DoseAlarmSync {
  DoseAlarmSync(
    this.db, {
    required this.enabled,
    required this.pending,
    required this.schedule,
    required this.cancel,
    required this.prefs,
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now;

  factory DoseAlarmSync.device(AppDatabase db) {
    final n = NotificationService.instance;
    return DoseAlarmSync(
      db,
      enabled: n.areNotificationsEnabled,
      pending: n.pendingIds,
      schedule: (o) => n.scheduleMedicineReminderChecked(
        id: alarmId(o.sourceId),
        medicineName: o.title,
        dosage: o.detail,
        instructions: o.note,
        scheduledAt: o.alertAt,
        logId: o.sourceId,
      ),
      cancel: n.cancelChecked,
      prefs: SharedPreferences.getInstance,
    );
  }

  final AppDatabase db;
  final Future<bool> Function() enabled;
  final Future<Set<int>> Function() pending;
  final Future<bool> Function(Occurrence) schedule;
  final Future<bool> Function(int) cancel;
  final Future<SharedPreferences> Function() prefs;
  final DateTime Function() clock;

  /// Dose alarms live in their own id range, clear of reminders (small ids)
  /// and their follow-ups (+500000).
  static const base = 1500000000, span = 500000000;
  static int alarmId(int logId) => base + logId % span;
  static bool isDoseAlarm(int id) => id >= base && id < base + span;

  /// How far ahead alarms are kept, and at most how many (Android allows
  /// about 500 pending alarms per app; reminders need room too).
  static const window = Duration(days: 7);
  static const cap = 150;
  static const _key = 'dose_alarms_v1';

  static Future<void>? _running;

  /// Runs one sync at a time; a call while one is running waits for it and
  /// then runs again, so the last change always wins.
  Future<void> sync() {
    final previous = _running ?? Future<void>.value();
    final next = previous.catchError((_) {}).then((_) => _sync());
    _running = next;
    return next.whenComplete(() {
      if (identical(_running, next)) _running = null;
    });
  }

  Future<void> _sync() async {
    final now = clock();
    final until = now.add(window);
    final fmt = DateFormat('yyyy-MM-dd');
    final from = fmt.format(now.subtract(const Duration(days: 1)));
    final to = fmt.format(until);
    final logs =
        await (db.select(db.medicineLogTable)..where(
              (l) =>
                  l.isTaken.equals(false) & l.dateStr.isBetweenValues(from, to),
            ))
            .get();
    final meds = {
      for (final m in await db.select(db.medicineTable).get()) m.id: m,
    };
    final wanted = <int, Occurrence>{};
    for (final o in doseOccurrences(logs, meds)) {
      if (!o.open || o.skipped) continue;
      final at = o.alertAt;
      if (!at.isAfter(now) || at.isAfter(until)) continue;
      wanted[alarmId(o.sourceId)] = o;
      if (wanted.length >= cap) break;
    }

    final store = await prefs();
    final Map<String, dynamic> known = () {
      try {
        return jsonDecode(store.getString(_key) ?? '{}')
            as Map<String, dynamic>;
      } catch (_) {
        return <String, dynamic>{};
      }
    }();
    final onPhone = (await pending()).where(isDoseAlarm).toSet();
    final next = <String, String>{};

    // Anything else still pending was taken, skipped, moved or stopped.
    for (final id in onPhone.difference(wanted.keys.toSet())) {
      await cancel(id);
    }

    final permitted = wanted.isNotEmpty && await enabled();
    for (final entry in wanted.entries) {
      final sig = _signature(entry.value);
      final key = '${entry.key}';
      if (onPhone.contains(entry.key) && known[key] == sig) {
        next[key] = sig;
        continue;
      }
      if (permitted && await schedule(entry.value)) next[key] = sig;
    }
    await store.setString(_key, jsonEncode(next));
  }

  static String _signature(Occurrence o) =>
      [o.alertAt.millisecondsSinceEpoch, o.title, o.detail, o.note].join('|');
}
