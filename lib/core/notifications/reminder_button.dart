import 'dart:ui';

import '../database/app_database.dart';
import '../services/reminder_actions.dart';
import 'notification_service.dart';
import 'reminder_alert_sync.dart';

/// Buttons on a reminder; the reminder's id follows.
const reminderDoneAction = 'reminder_done:';
const reminderLaterAction = 'reminder_later:';

/// Where every "Later" goes: one small choice of when (or to skip).
const remindLaterPath = '/remind-later';

String remindLaterRoute({Map<String, String> about = const {}}) =>
    Uri(path: remindLaterPath, queryParameters: about).toString();

/// The reminder a "Done" button is about, or null for any other button.
int? reminderDoneId(String actionId) => actionId.startsWith(reminderDoneAction)
    ? int.tryParse(actionId.substring(reminderDoneAction.length))
    : null;

/// "Done" on a reminder: its to-do is done too (a repeating reminder only
/// moves to its next time). Returns false when it was already handled.
Future<bool> finishReminder(
  AppDatabase db,
  int id, {
  required Future<void> Function(int id) sync,
}) async {
  final row = await db.reminderDao.getReminderById(id);
  if (row == null || !row.isActive) return false;
  final task = row.linkedTaskId;
  if (task != null &&
      row.repeatRule == null &&
      await db.taskDao.markComplete(task)) {
    await sync(id);
    return true;
  }
  return await ReminderActions(db, sync: sync).complete(id) != null;
}

/// Re-sets (or takes back) the alert of one changed reminder.
Future<void> syncReminderOnDevice(AppDatabase db, int id) async {
  if (await db.reminderDao.getReminderById(id) == null) {
    await NotificationService.instance.cancel(id);
  } else {
    await ReminderAlertSync.device(db).sync(ids: [id], onlyPending: true);
  }
}

/// "Done" tapped with Ascent closed.
Future<void> finishReminderWhileClosed(int id) async {
  DartPluginRegistrant.ensureInitialized();
  final db = AppDatabase();
  try {
    await NotificationService.instance.initialize();
    await finishReminder(db, id, sync: (id) => syncReminderOnDevice(db, id));
  } finally {
    await db.close();
  }
}
