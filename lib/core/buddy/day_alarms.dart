import 'package:drift/drift.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import '../notifications/notification_service.dart';
import 'day_state.dart';

/// Buttons on "Everything okay?". They work with the app closed.
const dayActionReplan = 'day_replan';
const dayActionUnwell = 'day_unwell';
const dayActionOff = 'day_off';

bool isDayAction(String actionId) =>
    actionId == dayActionReplan ||
    actionId == dayActionUnwell ||
    actionId == dayActionOff;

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

/// "Everything okay?": sent once, at the moment a day counts as slipped, in
/// place of every plan alarm after it. Null when the day is fine, already a
/// rest day, or that moment has passed (Home asks instead).
({DateTime at, String title, String body})? dayCheckNotice(
  DayPicture day,
  DateTime now, {
  bool redact = false,
}) {
  if (day.resting) return null;
  final at = slipMoment(day.tasks, day.lastSign);
  if (at == null || !at.isAfter(now)) return null;
  final slip = day.slip(at)!;
  return (
    at: at,
    title: 'Everything okay?',
    body: redact
        ? 'I’ve paused the rest of today’s plan reminders. Want to replan, or '
              'take today off?'
        : '${slip.line} I’ve paused the rest of today’s plan reminders. '
              'Want to replan, or take today off?',
  );
}

/// Cancels and re-sets the "Everything okay?" check for today and tomorrow.
Future<void> scheduleDayChecks(
  NotificationService service,
  List<DayPicture> days,
  DateTime now, {
  required bool redact,
}) async {
  for (final (i, d) in days.indexed) {
    await service.cancel(dayCheckIdBase + i);
    final n = dayCheckNotice(d, now, redact: redact);
    if (n == null) continue;
    await service.scheduleThingsCheckIn(
      id: dayCheckIdBase + i,
      at: n.at,
      title: n.title,
      body: n.body,
      payload: '/home',
      channelId: 'ascent_buddy_v1',
      channelName: 'Buddy check-ins',
      summary: 'Checking in',
      group: 'ascent.plan',
      actions: const [
        AndroidNotificationAction(dayActionReplan, 'Replan from now'),
        AndroidNotificationAction(dayActionUnwell, 'Not well'),
        AndroidNotificationAction(dayActionOff, 'Day off'),
      ],
    );
  }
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

/// Answers "Everything okay?" from its buttons; returns what to tell them.
Future<String> applyDayAction(
  AppDatabase db,
  String actionId, {
  DateTime Function()? clock,
}) async {
  final days = DayStates(db, clock: clock);
  if (actionId == dayActionReplan) return (await days.replan()).note;
  final kind = actionId == dayActionUnwell ? DayKind.unwell : DayKind.off;
  final row = await days.takeOff(kind);
  return '${restTitle(kind, '')}. ${restDetail(kind, row.movedTasks.length)}';
}
