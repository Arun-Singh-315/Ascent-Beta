import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../notifications/notification_service.dart';
import 'occurrence.dart';

/// Doses that ring together: every open dose due within a few minutes of
/// the first, so four doses at 8 pm make one notification, not four. It
/// also carries the doses from earlier that day still open, so the one
/// alert says what was missed.
@immutable
class DoseMoment {
  const DoseMoment(this.doses, {this.missed = const [], this.nudge = 0});

  /// Earliest first; never empty.
  final List<Occurrence> doses;

  /// Earlier the same day and still open.
  final List<Occurrence> missed;

  /// 0 for the alert itself; 1 for the one "still not taken" reminder 20
  /// minutes later (Arun's call, 15 Dec 2026: one follow-up, not two).
  final int nudge;

  Occurrence get first => doses.first;
  DateTime get at => first.alertAt.add(Duration(minutes: 20 * nudge));

  /// The same moment, [n] nudges on.
  DoseMoment nudged(int n) => DoseMoment(doses, missed: missed, nudge: n);
  List<int> get logIds => [for (final d in doses) d.sourceId];
}

/// [due] doses grouped into moments: each starts at the earliest dose not
/// yet in one, and takes every dose due within [window] of it. [open]
/// (all open doses) gives each moment the ones missed earlier that day.
List<DoseMoment> doseMoments(
  List<Occurrence> due, {
  List<Occurrence> open = const [],
  Duration window = const Duration(minutes: 10),
}) {
  final sorted = [...due]..sort((a, b) => a.alertAt.compareTo(b.alertAt));
  final out = <DoseMoment>[];
  var i = 0;
  while (i < sorted.length) {
    final start = sorted[i].alertAt;
    final group = <Occurrence>[];
    while (i < sorted.length && sorted[i].alertAt.difference(start) <= window) {
      group.add(sorted[i++]);
    }
    final ids = {for (final d in group) d.sourceId};
    final day = DateTime(start.year, start.month, start.day);
    out.add(
      DoseMoment(
        group,
        missed: [
          for (final o in open)
            if (!ids.contains(o.sourceId) &&
                o.alertAt.isBefore(start) &&
                !o.alertAt.isBefore(day))
              o,
        ]..sort((a, b) => a.alertAt.compareTo(b.alertAt)),
      ),
    );
  }
  return out;
}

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
      schedule: (m) => m.doses.length == 1 && m.missed.isEmpty && m.nudge == 0
          ? n.scheduleMedicineReminderChecked(
              id: alarmId(m.first.sourceId),
              medicineName: m.first.title,
              dosage: m.first.detail,
              instructions: m.first.note,
              scheduledAt: m.at,
              logId: m.first.sourceId,
            )
          : n.scheduleMedicineReminderChecked(
              id: momentId(m),
              medicineName: momentTitle(m),
              dosage: '',
              instructions: momentBody(m),
              scheduledAt: m.at,
              logId: m.first.sourceId,
              logIds: m.logIds,
            ),
      cancel: n.cancelChecked,
      prefs: SharedPreferences.getInstance,
    );
  }

  final AppDatabase db;
  final Future<bool> Function() enabled;
  final Future<Set<int>> Function() pending;
  final Future<bool> Function(DoseMoment) schedule;
  final Future<bool> Function(int) cancel;
  final Future<SharedPreferences> Function() prefs;
  final DateTime Function() clock;

  /// Dose alarms live in their own id range, clear of reminders (small ids)
  /// and their follow-ups (+500000).
  static const base = 1500000000, span = 500000000;
  static int alarmId(int logId) => base + logId % span;

  /// "Still not taken" follow-ups sit just above the dose alarms.
  static const nudgeBase = 2000000000;
  static int nudgeId(int logId, int n) =>
      nudgeBase + (logId % 70000000) * 2 + (n - 1);

  /// The phone id for [m]: its dose alarm, or one of its follow-ups.
  static int momentId(DoseMoment m) => m.nudge == 0
      ? alarmId(m.first.sourceId)
      : nudgeId(m.first.sourceId, m.nudge);
  static bool isDoseAlarm(int id) => id >= base && id < 2140000000;

  /// Whether a dose not marked taken reminds once more 20 minutes later
  /// (on unless turned off).
  static const keepRemindingKey = 'dose_keep_reminding_v1';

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
    final open = [
      for (final o in doseOccurrences(logs, meds))
        if (o.open && !o.skipped) o,
    ];
    final store = await prefs();
    final nudge = store.getBool(keepRemindingKey) ?? true;
    // Moments up to half an hour old can still have a follow-up to come.
    final due = [
      for (final o in open)
        if (o.alertAt.isAfter(now.subtract(const Duration(minutes: 31))) &&
            !o.alertAt.isAfter(until))
          o,
    ];
    final wanted = <int, DoseMoment>{};
    for (final m in doseMoments(due, open: open)) {
      for (var n = 0; n <= (nudge ? 1 : 0); n++) {
        final at = m.nudged(n);
        if (at.at.isAfter(now)) wanted[momentId(at)] = at;
      }
      if (wanted.length >= cap) break;
    }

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

  static String _signature(DoseMoment m) => [
    'n${m.nudge}',
    for (final o in m.doses)
      [o.alertAt.millisecondsSinceEpoch, o.title, o.detail, o.note].join('|'),
    'missed:${[for (final o in m.missed) o.sourceId].join(',')}',
  ].join(';');
}

String _clock(DateTime t) => DateFormat('h:mm a').format(t).toLowerCase();

/// "3 medicines now" (or the one dose's name when it carries what was
/// missed).
String momentTitle(DoseMoment m) => m.nudge > 0
    ? (m.doses.length == 1
          ? 'Still not taken: ${m.first.title}'
          : 'Still not taken: ${m.doses.length} medicines')
    : m.doses.length == 1
    ? (m.first.detail.trim().isEmpty
          ? m.first.title
          : '${m.first.title} · ${m.first.detail}')
    : '${m.doses.length} medicines now';

/// One line per dose ("Dolo 1 tablet", "Iron 1 tablet") then
/// "Still open: Zinc 9:00 am". Several lines show as a list in the
/// notification, one dose per row.
String momentBody(DoseMoment m) {
  final now = m.doses.length == 1
      ? (m.first.note.trim().isEmpty ? 'Due now' : m.first.note.trim())
      : [
          for (final d in m.doses)
            d.detail.trim().isEmpty ? d.title : '${d.title} · ${d.detail}',
        ].join('\n');
  final from = m.nudge > 0 ? 'From ${_clock(m.first.alertAt)} · ' : '';
  if (m.missed.isEmpty) return '$from$now';
  final missed = [
    for (final o in m.missed.take(3)) '${o.title} ${_clock(o.at)}',
    if (m.missed.length > 3) '+${m.missed.length - 3} more',
  ].join(', ');
  return '$from$now\nStill open: $missed';
}
