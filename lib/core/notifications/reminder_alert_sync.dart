import '../buddy/day_alarms.dart';
import '../database/app_database.dart';
import '../services/home_capture_service.dart';
import 'notification_copy.dart';
import 'notification_service.dart';
import '../actions/thing_action.dart';
import '../contacts/phone_contacts.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<bool> scheduleReminderOnDevice(AppDatabase db, Reminder r) async {
  // Silent while its day is off or slipped; it's set again when that ends.
  if (await isReminderHeld(r.id)) return true;
  if (!r.alarmEnabled) {
    final dose =
        await (db.select(db.medicineLogTable)
              ..where((l) => l.linkedReminderId.equals(r.id))
              ..limit(1))
            .getSingleOrNull();
    final medicine = dose == null
        ? null
        : await db.medicineDao.getMedicineById(dose.medicineId);
    if (medicine != null) {
      return NotificationService.instance.scheduleMedicineReminderChecked(
        id: r.id,
        copy: notificationCopyFor(NotifyKind.dose, [
          NotifyItem(
            medicine.name,
            detail: medicine.dosage,
            note: medicine.instructions,
            at: r.scheduledAt,
          ),
        ]),
        scheduledAt: r.scheduledAt,
      );
    }
  }
  final booking =
      await (db.select(db.bookingTable)
            ..where((b) => b.reminderId.equals(r.id))
            ..where((b) => b.deletedAt.isNull())
            ..limit(1))
          .getSingleOrNull();
  final routineAlertLink = await db.planDao.getAlertLinkForReminder(r.id);
  final isRoutineCheckIn = routineAlertLink?.role == 'check_in';
  final plan = routineAlertLink == null
      ? await HomeCaptureService(db).planForReminder(r.id)
      : null;
  final checkIn = isRoutineCheckIn || plan?.checkIn?.id == r.id;
  final payload = booking != null
      ? '/travel/booking?id=${booking.id}'
      : routineAlertLink != null
      ? (isRoutineCheckIn
            ? '/home?checkin=${r.id}&at=${r.scheduledAt.millisecondsSinceEpoch}&occ=${routineAlertLink.occurrenceId}'
            : '/home?session=${routineAlertLink.occurrenceId}&reminder=${r.id}&at=${r.scheduledAt.millisecondsSinceEpoch}')
      : plan == null
      ? (r.linkedTaskId != null
            ? '/things?focus=${r.linkedTaskId}'
            : NotificationService.remindersDestination)
      : checkIn
      ? '/home?checkin=${r.id}&at=${r.scheduledAt.millisecondsSinceEpoch}'
      : (r.linkedTaskId != null ? '/things?focus=${r.linkedTaskId}' : '/home');
  final call = checkIn ? null : await _callFor(db, r);
  return NotificationService.instance.scheduleReminderNotificationChecked(
    call: call,
    id: r.id,
    title: r.title,
    scheduledAt: r.scheduledAt,
    alarmEnabled: r.alarmEnabled,
    destination: payload,
    checkIn: checkIn,
  );
}

class ReminderAlertSyncResult {
  const ReminderAlertSyncResult(
    this.total,
    this.scheduled, {
    this.resetSucceeded = true,
  });
  final int total, scheduled;
  final bool resetSucceeded;
  bool get complete => resetSucceeded && total == scheduled;
  String get message => complete
      ? '$scheduled upcoming reminder alerts scheduled.'
      : '$scheduled of $total reminder alerts scheduled. Check notification permissions and retry.';
}

class ReminderAlertSync {
  ReminderAlertSync(
    this.db, {
    required this.enabled,
    required this.schedule,
    required this.reset,
    this.cancel,
  });
  factory ReminderAlertSync.device(AppDatabase db) => ReminderAlertSync(
    db,
    enabled: NotificationService.instance.areNotificationsEnabled,
    schedule: (r) => scheduleReminderOnDevice(db, r),
    reset: NotificationService.instance.cancelAllChecked,
    cancel: NotificationService.instance.cancelChecked,
  );
  final AppDatabase db;
  final Future<bool> Function() enabled, reset;
  final Future<bool> Function(Reminder) schedule;
  final Future<bool> Function(int)? cancel;
  Future<ReminderAlertSyncResult> sync({
    bool replaceAll = false,
    bool onlyPending = false,
    List<int>? ids,
  }) async {
    final reminders = (await db.reminderDao.watchAllReminders().first)
        .where(
          (r) =>
              (ids == null || ids.contains(r.id)) &&
              (onlyPending
                  ? r.alertSyncPending
                  : r.isActive && r.scheduledAt.isAfter(DateTime.now())),
        )
        .toList();
    if (reminders.isEmpty && !replaceAll) {
      return const ReminderAlertSyncResult(0, 0);
    }
    if (replaceAll && !await reset()) {
      return ReminderAlertSyncResult(
        reminders.length,
        0,
        resetSucceeded: false,
      );
    }
    final permitted = await enabled();
    var count = 0;
    for (final reminder in reminders) {
      try {
        final succeeded =
            !reminder.isActive || !reminder.scheduledAt.isAfter(DateTime.now())
            ? await (cancel?.call(reminder.id) ?? Future.value(false))
            : permitted && await schedule(reminder);
        if (succeeded) {
          if (reminder.alertSyncPending) {
            if (!await db.reminderDao.acknowledgeAlertSync(reminder)) continue;
          }
          count++;
        }
      } catch (_) {}
    }
    return ReminderAlertSyncResult(reminders.length, count);
  }
}

Future<String> finishRestoredAlerts(
  AppDatabase db,
  SharedPreferences prefs,
) async {
  final result = await ReminderAlertSync.device(db).sync(replaceAll: true);
  if (result.complete) await prefs.remove('ascent_restore_alert_sync_v1');
  final message = 'Workspace restored. ${result.message}';
  await prefs.setString('ascent_restore_notice_v1', message);
  return message;
}

/// A reminder for a to-do with an action gets it as a button: "Call Mom"
/// (the saved person, or the one contact that clearly matches), "Message
/// Mom" once someone is saved, "Watch", "Directions", "Open Swiggy".
Future<({String id, String label})?> _callFor(
  AppDatabase db,
  Reminder r,
) async {
  final taskId = r.linkedTaskId;
  if (taskId == null) return null;
  final task = await db.taskDao.getTaskById(taskId);
  if (task == null) return null;
  final action = thingActionFor(task.title, notes: task.notes);
  if (action == null) return null;
  final person =
      action.kind == ThingActionKind.call ||
      action.kind == ThingActionKind.message;
  if (!person) return (id: 'open_task:$taskId', label: action.label);
  var who = await db.taskDao.contactFor(taskId);
  if (who == null && action.kind == ThingActionKind.call) {
    try {
      const phone = PhoneContacts();
      if (await phone.granted()) {
        final found = await phone.search(action.target!, limit: 2);
        if (found.length == 1) {
          await db.taskDao.setContact(
            taskId,
            found.single.name,
            found.single.phone,
          );
          who = await db.taskDao.contactFor(taskId);
        }
      }
    } catch (_) {}
  }
  if (who == null) return null;
  final first = who.name.trim().split(RegExp(r'\s+')).first;
  final verb = action.kind == ThingActionKind.call ? 'Call' : 'Message';
  return (
    id: action.kind == ThingActionKind.call
        ? 'call_task:$taskId'
        : 'open_task:$taskId',
    label: first.isEmpty ? '$verb now' : '$verb $first',
  );
}
