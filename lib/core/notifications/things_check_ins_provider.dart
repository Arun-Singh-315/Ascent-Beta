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
import 'notification_service.dart';
import 'things_check_in.dart';

/// Refresh on edits, resume and day changes. Serialize replacement so a completed
/// task cannot be reintroduced by an older in-flight scheduling pass.
final thingsCheckInsProvider = Provider<void>((ref) {
  final db = ref.watch(databaseProvider);
  final service = NotificationService.instance;
  Timer? debounce, midnight;
  var disposed = false, running = false, dirty = false;

  Future<void> pass() async {
    do {
      dirty = false;
      // Plans of many days make today's steps (once a day; cheap after).
      try {
        await BuddyPlans(db).rollOver(DateTime.now());
        await WaterAlertSync(db, service: service).sync();
        if (await rollRepeatingReminders(db, DateTime.now()) > 0) {
          await ReminderAlertSync.device(db).sync(onlyPending: true);
        }
      } catch (_) {
        // A plan that can't roll over shouldn't stop the reminders.
      }
      // Clear up to 30 potential slots for the 7-day horizon
      for (var id = 830100; id < 830130; id++) {
        await service.cancel(id);
      }
      // The buddy's follow-ups and morning plans.
      for (var id = 830200; id < 830242; id++) {
        await service.cancel(id);
      }
      if (disposed) break;
      final enabled = ref.read(thingsCheckInsEnabledProvider);
      final lock = ref.read(appLockProvider);
      final muted = lock.isEnabled && !lock.allowNotifications;
      // A plan the person made asked for these, so they come even with
      // the general check-ins off.
      if (muted) {
        await cancelPlanAlerts(service);
        // Nobody can be told why, so nothing is kept silent.
        await holdReminders(db, service, const {});
      } else {
        await schedulePlanAlerts(
          db,
          service,
          redact: lock.isEnabled && lock.redactNotificationContent,
        );
      }
      if (disposed || dirty) continue;
      if (!enabled || muted) {
        continue;
      }
      final tasks = await db.select(db.taskTable).get();
      final reminders = await db.select(db.reminderTable).get();
      if (disposed || dirty) continue;
      final days = await dayPictures(db, DateTime.now());
      final plan = ThingsCheckIn.plan(
        now: DateTime.now(),
        tasks: tasks,
        reminders: reminders,
        privateThoughtIds: const <int>{},
        redact: lock.isEnabled && lock.redactNotificationContent,
        horizonDays: 7,
      ).where((c) => !dayHolds(days, c.at)).toList();
      for (var i = 0; i < plan.length && !disposed && !dirty; i++) {
        final item = plan[i];
        final actions = <AndroidNotificationAction>[];
        for (final a in item.actions) {
          switch (a) {
            case 'things_start':
              actions.add(
                const AndroidNotificationAction(
                  'things_start',
                  'Start',
                  showsUserInterface: true,
                ),
              );
              break;
            case 'things_done':
              actions.add(
                const AndroidNotificationAction(
                  'things_done',
                  'Done',
                  showsUserInterface: true,
                ),
              );
              break;
            case 'things_snooze':
              actions.add(
                const AndroidNotificationAction(
                  'things_snooze',
                  'Snooze (30m)',
                  showsUserInterface: true,
                ),
              );
              break;
            case 'things_carry':
              actions.add(
                const AndroidNotificationAction(
                  'things_carry',
                  'Carry over',
                  showsUserInterface: true,
                ),
              );
              break;
            case 'things_review':
              actions.add(
                const AndroidNotificationAction(
                  'things_review',
                  'Review',
                  showsUserInterface: true,
                ),
              );
              break;
          }
        }

        final isWrapup = item.type == ThingsNotificationType.eveningWrapUp;
        await service.scheduleThingsCheckIn(
          id: 830100 + i,
          at: item.at,
          title: item.message.title,
          body: item.message.body,
          payload: item.payload ?? '/things',
          channelId: isWrapup
              ? 'ascent_things_wrapup_v1'
              : 'ascent_things_check_ins_v1',
          channelName: isWrapup
              ? 'Dayboard evening wrap-up'
              : 'Dayboard check-ins',
          actions: actions.isNotEmpty ? actions : null,
        );
      }
      if (disposed || dirty) continue;
      await _scheduleBuddy(
        db,
        service,
        days,
        redact: lock.isEnabled && lock.redactNotificationContent,
      );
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

/// Schedules the buddy's own check-ins: "did you get to it?" when each
/// follow-up is due (with Done / Not yet), and the 8:30 morning plan for
/// today and tomorrow.
Future<void> _scheduleBuddy(
  AppDatabase db,
  NotificationService service,
  List<DayPicture> days, {
  required bool redact,
}) async {
  final now = DateTime.now();
  final open = await BuddyFollowUps(db).open();
  final notices = <(int, BuddyNotice)>[
    for (final (i, n) in followUpNotices(open, now, redact: redact).indexed)
      if (!dayHolds(days, n.at)) (830200 + i, n),
  ];
  final q = db.selectOnly(db.medicineLogTable)
    ..addColumns([db.medicineLogTable.linkedTaskId])
    ..where(db.medicineLogTable.linkedTaskId.isNotNull());
  final hidden = {
    for (final r in await q.get())
      if (r.read(db.medicineLogTable.linkedTaskId) case final int id) id,
  };
  for (var d = 0; d < 2; d++) {
    final day = DateTime(now.year, now.month, now.day + d);
    final tasks =
        await (db.select(db.taskTable)..where(
              (t) =>
                  t.isArchived.equals(false) &
                  t.isDailyStanding.equals(false) &
                  t.actualCompletedDate.isNull() &
                  t.plannedDate.isBiggerOrEqualValue(day) &
                  t.plannedDate.isSmallerThanValue(
                    day.add(const Duration(days: 1)),
                  ),
            ))
            .get();
    final n = morningNotice(
      day,
      [
        for (final t in tasks)
          if (!hidden.contains(t.id)) t,
      ],
      now,
      redact: redact,
      afterSick:
          (days[d].before?.resting ?? false) && days[d].before!.what.isSick,
    );
    if (n != null && !dayHolds(days, n.at)) notices.add((830240 + d, n));
  }
  for (final (id, n) in notices) {
    await service.scheduleThingsCheckIn(
      id: id,
      at: n.at,
      title: n.title,
      body: n.body,
      payload: n.payload,
      channelId: 'ascent_buddy_v1',
      channelName: 'Buddy check-ins',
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
