import 'dart:async';
import 'package:drift/drift.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../buddy/buddy_plans.dart';
import '../buddy/plan_days.dart';
import '../services/reminder_actions.dart';
import 'reminder_alert_sync.dart';
import 'water_alerts.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../buddy/buddy_check_ins.dart';
import '../database/app_database.dart';
import '../buddy/buddy_follow_ups.dart';
import '../buddy/day_alarms.dart';
import '../buddy/day_state.dart';
import '../buddy/plan_alert_actions.dart';
import '../providers/database_provider.dart';
import '../providers/settings_provider.dart';
import '../security/app_lock_provider.dart';
import '../occurrences/occurrence.dart';
import '../promises/promise_providers.dart';
import 'day_brief.dart';
import 'notification_channels.dart';
import 'notification_policy.dart';
import 'notification_service.dart';

/// Refresh on edits, resume and day changes. Serialize replacement so a completed
/// task cannot be reintroduced by an older in-flight scheduling pass.
final thingsCheckInsProvider = Provider<void>((ref) {
  final db = ref.watch(databaseProvider);
  final service = NotificationService.instance;
  Timer? debounce, midnight;
  var disposed = false, running = false, dirty = false;

  Future<void> once() async {
    // Plans of many days make today's steps (once a day; cheap after).
    try {
      await BuddyPlans(db).rollOver(DateTime.now());
      if (await rollRepeatingReminders(db, DateTime.now()) > 0) {
        await ReminderAlertSync.device(db).sync(onlyPending: true);
      }
    } catch (_) {
      // A plan that can't roll over shouldn't stop the reminders.
    }
    for (var id = _noteIds; id < _noteIds + 30; id++) {
      await service.cancel(id);
    }
    for (var id = _followUpIds; id < _followUpIds + 42; id++) {
      await service.cancel(id);
    }
    if (disposed) return;
    final lock = ref.read(appLockProvider);
    final muted = lock.isEnabled && !lock.allowNotifications;
    final redact = lock.isEnabled && lock.redactNotificationContent;
    final on = ref.read(thingsCheckInsEnabledProvider) && !muted;
    // In the order the day's limit is shared out: the brief, plans,
    // follow-ups, and water takes what is left.
    await _scheduleNotes(db, service, on: on, redact: redact);
    if (disposed || dirty) return;
    // A plan the person made asked for these, so they come even with the
    // check-ins off.
    if (muted) {
      await cancelPlanAlerts(service);
      // Nobody can be told why, so nothing is kept silent.
      await holdReminders(db, service, const {});
    } else {
      await schedulePlanAlerts(db, service, redact: redact);
    }
    if (disposed || dirty) return;
    await _scheduleFollowUps(db, service, on: on, redact: redact);
    if (disposed || dirty) return;
    await WaterAlertSync(db, service: service).sync();
  }

  Future<void> pass() async {
    do {
      dirty = false;
      await once();
    } while (dirty && !disposed);
  }

  Future<void> sync() async {
    if (running || disposed) return;
    running = true;
    try {
      // One batch: alerts that come out the same are left alone, so a
      // tick that changes nothing costs (almost) nothing.
      await service.batch(pass);
    } catch (error) {
      debugPrint('Things check-ins deferred: $error');
    } finally {
      running = false;
    }
  }

  void refresh() {
    if (disposed) return;
    dirty = true;
    debounce?.cancel();
    debounce = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(sync()),
    );
    midnight?.cancel();
    final now = DateTime.now();
    midnight = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      refresh,
    );
  }

  // Only "something changed" (never whole tables), and for sessions only
  // a start or stop: a running timer's saves don't wake this.
  final changes = db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          db.taskTable,
          db.buddyFollowUpTable,
          db.reminderTable,
          db.buddyPlanTable,
          db.waterLogTable,
          db.dayStateTable,
        ]),
      )
      .listen((_) => refresh());
  final isRunning = db.timeSessionTable.status.equals('running');
  final sessions =
      (db.selectOnly(db.timeSessionTable)
            ..addColumns([db.timeSessionTable.id.count()])
            ..where(isRunning))
          .map((r) => r.read(db.timeSessionTable.id.count()) ?? 0)
          .watchSingle()
          .distinct()
          .listen((_) => refresh());
  ref.listen(thingsCheckInsEnabledProvider, (_, _) => refresh());
  ref.listen(appLockProvider, (_, _) => refresh());
  ref.listen(quietHoursProvider, (_, _) {
    refresh();
    // Reminders and promises are set one by one; louder or softer now.
    unawaited(() async {
      try {
        await ReminderAlertSync.device(db).sync();
        await ref.read(promiseServiceProvider).syncAllNudges();
      } catch (_) {
        // Saved; they follow at the next start.
      }
    }());
  });
  final lifecycle = AppLifecycleListener(
    onResume: () {
      // A notification button may have acted while we were away.
      service.forgetScheduled();
      refresh();
    },
  );
  refresh();
  ref.onDispose(() {
    disposed = true;
    debounce?.cancel();
    midnight?.cancel();
    lifecycle.dispose();
    unawaited(changes.cancel());
    unawaited(sessions.cancel());
  });
});

/// The morning brief and evening wrap (and, before them, older check-ins).
const _noteIds = 830100;

/// "Did you get to it?" (and, before them, older morning notices).
const _followUpIds = 830200;

/// The silent morning brief and evening wrap, today and tomorrow.
Future<void> _scheduleNotes(
  AppDatabase db,
  NotificationService service, {
  required bool on,
  required bool redact,
}) async {
  final now = DateTime.now();
  final notes = <DayNote>[];
  if (on) {
    final days = await dayPictures(db, now);
    final logs = await (db.select(
      db.medicineLogTable,
    )..where((l) => l.isTaken.equals(false))).get();
    final meds = {
      for (final m in await db.select(db.medicineTable).get()) m.id: m,
    };
    final doses = [
      for (final o in doseOccurrences(logs, meds))
        if (o.open && !o.skipped) o.at,
    ];
    final hidden = {for (final l in logs) ?l.linkedTaskId};
    final hiddenReminders = {for (final l in logs) ?l.linkedReminderId};
    final tasks = [
      for (final t
          in await (db.select(db.taskTable)..where(
                (t) =>
                    t.isArchived.equals(false) &
                    t.isDailyStanding.equals(false) &
                    t.actualCompletedDate.isNull() &
                    t.plannedDate.isNotNull(),
              ))
              .get())
        if (!hidden.contains(t.id)) t,
    ];
    final reminders = [
      for (final r in await (db.select(
        db.reminderTable,
      )..where((r) => r.isActive.equals(true))).get())
        if (!hiddenReminders.contains(r.id)) r,
    ];
    for (final (i, picture) in days.indexed) {
      final day = DateTime(now.year, now.month, now.day + i);
      final before = picture.before;
      final brief = morningBrief(
        day,
        now: now,
        tasks: tasks,
        doses: {
          for (final d in doses)
            if (d.year == day.year && d.month == day.month && d.day == day.day)
              d,
        },
        reminders: reminders,
        redact: redact,
        afterSick: (before?.resting ?? false) && before!.what.isSick,
      );
      final wrap = eveningWrap(day, now: now, tasks: tasks, redact: redact);
      for (final n in [brief, wrap]) {
        if (n != null && !dayHolds(days, n.at)) notes.add(n);
      }
    }
  }
  await (await NotifyBudget.open(
    now,
  )).plan('brief', [for (final n in notes) n.at]);
  for (final (i, n) in notes.indexed) {
    await service.scheduleNotice(
      id: _noteIds + i,
      at: n.at,
      copy: n.copy,
      channel: NotifyChannel.brief,
      payload: n.payload,
      actions: n.payload == '/morning-checkin'
          ? const [
              AndroidNotificationAction(
                'morning_checkin_open',
                'Quick check-in',
                showsUserInterface: true,
              ),
            ]
          : n.payload != '/things'
          ? null
          : const [
              AndroidNotificationAction(
                'things_review',
                'Review the day',
                showsUserInterface: true,
              ),
            ],
    );
  }
}

/// "Did you get to it?" when each follow-up is due, with Done / Not yet.
Future<void> _scheduleFollowUps(
  AppDatabase db,
  NotificationService service, {
  required bool on,
  required bool redact,
}) async {
  final now = DateTime.now();
  final budget = await NotifyBudget.open(now);
  var notices = const <BuddyNotice>[];
  if (on) {
    final days = await dayPictures(db, now);
    final open = await BuddyFollowUps(db).open();
    notices = budget.fit('followUps', [
      for (final n in followUpNotices(open, now, redact: redact))
        if (!dayHolds(days, n.at)) n,
    ], (n) => n.at);
  }
  await budget.plan('followUps', [for (final n in notices) n.at]);
  for (final (i, n) in notices.indexed) {
    await service.scheduleNotice(
      id: _followUpIds + i,
      at: n.at,
      copy: n.copy,
      channel: NotifyChannel.steps,
      payload: n.payload,
      actions: n.followUpId == null
          ? null
          : const [
              AndroidNotificationAction(
                'buddy_done',
                'Done',
                showsUserInterface: true,
              ),
              AndroidNotificationAction(
                'buddy_later',
                'Not yet',
                showsUserInterface: true,
              ),
            ],
    );
  }
}
