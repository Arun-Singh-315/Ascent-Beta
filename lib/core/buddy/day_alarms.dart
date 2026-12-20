import 'package:drift/drift.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../notifications/notification_channels.dart';
import '../notifications/notification_copy.dart';
import '../notifications/notification_service.dart';
import 'day_state.dart';

/// Buttons on "All good with you?". They work with the app closed.
const dayActionReplan = 'day_replan';
const dayActionOff = 'day_off';

bool isDayAction(String actionId) =>
    actionId == dayActionReplan || actionId == dayActionOff;

/// One slot for today and one for tomorrow.
const dayCheckIdBase = 830260;

/// Reminders silenced because the day slipped or is a rest day.
const _heldKey = 'ascent_held_reminders_v1';

/// Today and tomorrow, as the alarms need them.
Future<List<DayPicture>> dayPictures(AppDatabase db, DateTime now) async {
  final store = DayStates(db, clock: () => now);
  return [
    await store.picture(now),
    await store.picture(DateTime(now.year, now.month, now.day + 1)),
  ];
}

/// Whether a plan alarm at [at] stays silent on any of [days].
bool dayHolds(List<DayPicture> days, DateTime at) =>
    days.any((d) => d.holds(at));

/// "All good with you?": sent once, at the moment a day counts as slipped, in
/// place of every plan alarm after it. Null when the day is fine, already a
/// rest day, or that moment has passed (Home asks instead).
({DateTime at, NotificationCopy copy})? dayCheckNotice(
  DayPicture day,
  DateTime now, {
  bool redact = false,
}) {
  if (day.resting) return null;
  final at = slipMoment(day.tasks, day.lastSign);
  if (at == null || !at.isAfter(now)) return null;
  return (
    at: at,
    copy: notificationCopyFor(NotifyKind.dayCheck, [
      NotifyItem(day.slip(at)!.line),
    ], redact: redact),
  );
}

/// Cancels and re-sets the "All good with you?" check for today and tomorrow;
/// returns when they come. "Not well" is asked on Home, where a tap leads.
Future<List<DateTime>> scheduleDayChecks(
  NotificationService service,
  List<DayPicture> days,
  DateTime now, {
  required bool redact,
}) async {
  final times = <DateTime>[];
  for (final (i, d) in days.indexed) {
    await service.cancel(dayCheckIdBase + i);
    final n = dayCheckNotice(d, now, redact: redact);
    if (n == null) continue;
    times.add(n.at);
    await service.scheduleNotice(
      id: dayCheckIdBase + i,
      at: n.at,
      copy: n.copy,
      channel: NotifyChannel.steps,
      payload: '/home',
      actions: const [
        AndroidNotificationAction(dayActionReplan, 'Replan from now'),
        AndroidNotificationAction(dayActionOff, 'Day off'),
      ],
    );
  }
  return times;
}

/// The reminders that stay silent on [days]: those that belong to a planned
/// thing. Important (starred) things, medicine and reminders set on their
/// own always ring.
Future<Set<int>> remindersToHold(
  AppDatabase db,
  List<DayPicture> days,
  DateTime now,
) async {
  if (days.every((d) => d.quietFrom == null)) return const {};
  final r = db.reminderTable, t = db.taskTable, l = db.medicineLogTable;
  final rows =
      await (db.select(r).join([innerJoin(t, t.id.equalsExp(r.linkedTaskId))])
            ..where(
              r.isActive.equals(true) &
                  r.scheduledAt.isBiggerThanValue(now) &
                  r.scheduledAt.isSmallerThanValue(
                    DateTime(now.year, now.month, now.day + 2),
                  ) &
                  t.priority.equals('high').not(),
            ))
          .get();
  final doses = {
    for (final d in await (db.select(
      l,
    )..where((d) => d.linkedReminderId.isNotNull())).get())
      d.linkedReminderId!,
  };
  return {
    for (final row in rows.map((x) => x.readTable(r)))
      if (!doses.contains(row.id) && dayHolds(days, row.scheduledAt)) row.id,
  };
}

/// Whether reminder [id] is being kept silent right now.
Future<bool> isReminderHeld(int id) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_heldKey) ?? const []).contains('$id');
  } catch (_) {
    return false;
  }
}

/// Silences the reminders in [hold] and lets go of the ones that were silent
/// before: those are marked pending, so the reminder sync sets them again.
Future<void> holdReminders(
  AppDatabase db,
  NotificationService service,
  Set<int> hold,
) async {
  final prefs = await SharedPreferences.getInstance();
  final before = {
    for (final id in prefs.getStringList(_heldKey) ?? const <String>[])
      ?int.tryParse(id),
  };
  // Saved first, so a reminder sync running right now already knows.
  await prefs.setStringList(_heldKey, [for (final id in hold) '$id']);
  for (final id in hold) {
    await service.cancel(id);
  }
  final free = before.difference(hold);
  if (free.isEmpty) return;
  await (db.update(db.reminderTable)..where(
        (r) =>
            r.id.isIn(free) &
            r.isActive.equals(true) &
            r.scheduledAt.isBiggerThanValue(DateTime.now()),
      ))
      .write(const ReminderTableCompanion(alertSyncPending: Value(true)));
}

/// Answers "All good with you?" from its buttons; returns what to tell them.
Future<String> applyDayAction(
  AppDatabase db,
  String actionId, {
  DateTime Function()? clock,
}) async {
  final days = DayStates(db, clock: clock);
  if (actionId == dayActionReplan) return (await days.replan()).note;
  final row = await days.takeOff(DayKind.off);
  return '${restTitle(DayKind.off, '')}. '
      '${restDetail(DayKind.off, row.movedTasks.length)}';
}
