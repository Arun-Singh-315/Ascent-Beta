import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../notifications/notification_copy.dart';
import '../notifications/notification_policy.dart';
import '../notifications/notification_service.dart';
import 'occurrence.dart';

/// Doses that ring together: every open dose due within a few minutes of
/// the first, so four doses at 8 pm make one notification, not four. It
/// also carries the doses from earlier that day still open, so the one
/// alert says what was missed, plus optional Care Plan titles (e.g. Heart,
/// Blood Pressure, Cholesterol) so notifications stay clearly categorized.
@immutable
class DoseMoment {
  const DoseMoment(
    this.doses, {
    this.missed = const [],
    this.planNames = const {},
    this.nudge = 0,
  });

  /// Earliest first; never empty.
  final List<Occurrence> doses;

  /// Earlier the same day and still open.
  final List<Occurrence> missed;

  /// Optional Care Plan title per dose `sourceId` (e.g. `{42: 'Heart'}`).
  final Map<int, String> planNames;

  /// 0 for the alert itself; 1 for the one "still not taken" reminder 20
  /// minutes later (Arun's call, 15 Dec 2026: one follow-up, not two).
  final int nudge;

  Occurrence get first => doses.first;
  DateTime get at => first.alertAt.add(Duration(minutes: 20 * nudge));

  /// The same moment, [n] nudges on.
  DoseMoment nudged(int n) =>
      DoseMoment(doses, missed: missed, planNames: planNames, nudge: n);
  List<int> get logIds => [for (final d in doses) d.sourceId];

  /// Distinct non-empty Care Plan names in order of first appearance.
  List<String> get distinctPlans {
    final seen = <String>{};
    final out = <String>[];
    for (final d in doses) {
      final name = (planNames[d.sourceId] ?? '').trim();
      if (name.isNotEmpty && seen.add(name)) out.add(name);
    }
    return out;
  }
}

/// [due] doses grouped into moments: each starts at the earliest dose not
/// yet in one, and takes every dose due within [window] of it. [open]
/// (all open doses) gives each moment the ones missed earlier that day.
List<DoseMoment> doseMoments(
  List<Occurrence> due, {
  List<Occurrence> open = const [],
  Map<int, String> planNames = const {},
  Duration window = notifyMoment,
}) {
  return [
    for (final group in byMoment(due, (o) => o.alertAt, window: window))
      DoseMoment(
        group,
        missed: _missedBefore(group, open),
        planNames: {
          for (final o in group)
            if (planNames[o.sourceId] != null)
              o.sourceId: planNames[o.sourceId]!,
        },
      ),
  ];
}

List<Occurrence> _missedBefore(List<Occurrence> group, List<Occurrence> open) {
  final ids = {for (final d in group) d.sourceId};
  final start = group.first.alertAt;
  final day = DateTime(start.year, start.month, start.day);
  return [
    for (final o in open)
      if (!ids.contains(o.sourceId) &&
          o.alertAt.isBefore(start) &&
          !o.alertAt.isBefore(day))
        o,
  ]..sort((a, b) => a.alertAt.compareTo(b.alertAt));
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
      schedule: (m) => n.scheduleMedicineReminderChecked(
        id: momentId(m),
        copy: doseCopy(m),
        scheduledAt: m.at,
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
    final plans = {
      for (final p in await db.select(db.carePlanTable).get())
        if (!p.isArchived) p.id: p.title.trim(),
    };
    final planNames = <int, String>{};
    for (final l in logs) {
      final planId = meds[l.medicineId]?.carePlanId;
      final title = planId == null ? null : plans[planId];
      if (title != null && title.isNotEmpty) {
        planNames[l.id] = title;
      }
    }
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
    for (final m in doseMoments(due, open: open, planNames: planNames)) {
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

  // "v3": includes Care Plan category names (e.g. Heart, BP, Cholesterol).
  static String _signature(DoseMoment m) => [
    'v3',
    'n${m.nudge}',
    for (final o in m.doses)
      [
        o.alertAt.millisecondsSinceEpoch,
        o.title,
        o.detail,
        o.note,
        m.planNames[o.sourceId] ?? '',
      ].join('|'),
    'missed:${[for (final o in m.missed) o.sourceId].join(',')}',
  ].join(';');
}

/// Condition-aware dose notification copy: tags Heart / BP / Cholesterol /
/// custom Care Plan names directly in the title, line items, and summary when
/// medicines belong to plans, while keeping ungrouped doses clean and concise.
NotificationCopy doseCopy(DoseMoment m) {
  final plans = m.distinctPlans;
  final again = m.nudge > 0;
  final base = notificationCopyFor(
    again ? NotifyKind.doseAgain : NotifyKind.dose,
    [
      for (final d in m.doses)
        NotifyItem(
          m.planNames[d.sourceId] == null
              ? d.title
              : '[${m.planNames[d.sourceId]}] ${d.title}',
          detail: d.detail,
          note: d.note,
          at: m.first.alertAt,
        ),
    ],
    alsoOpen: [for (final o in m.missed) NotifyItem(o.title, at: o.at)],
  );
  if (plans.isEmpty) return base;

  final at = notifyClock(m.first.alertAt);
  final planTag = plans.length <= 2
      ? plans.join(', ')
      : '${plans.take(2).join(', ')} +${plans.length - 2}';
  final summary = 'Care · $planTag · $at';

  if (m.doses.length == 1) {
    final d = m.doses.first;
    final pName = plans.first;
    final title = again
        ? 'Did you take ${d.title}?'
        : 'Time for ${d.title}${d.detail.isEmpty ? '' : ', ${d.detail}'}';
    final lines = [
      again
          ? '$pName · Due at $at${d.note.isEmpty ? '' : ' · ${d.note}'}'
          : '$pName · ${d.note.isEmpty ? 'due $at' : '${d.note} · due $at'}',
      if (m.missed.isNotEmpty)
        'Still open: ${m.missed.take(3).map((o) => '${o.title} ${notifyClock(o.at)}').join(', ')}',
    ];
    return NotificationCopy(
      title.length <= notifyTitleMax
          ? title
          : '${title.substring(0, notifyTitleMax - 1).trimRight()}…',
      lines,
      summary,
    );
  }

  final multiTitle = again
      ? 'Did you take $planTag? (${m.doses.length})'
      : '$planTag · ${m.doses.length} medicines';
  return NotificationCopy(
    multiTitle.length <= notifyTitleMax
        ? multiTitle
        : '${multiTitle.substring(0, notifyTitleMax - 1).trimRight()}…',
    base.lines,
    summary,
  );
}
