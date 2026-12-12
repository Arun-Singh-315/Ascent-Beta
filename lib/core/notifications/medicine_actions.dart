import 'dart:ui';

import '../database/app_database.dart';
import '../medicine/medicine_service.dart';
import '../occurrences/dose_alarm_sync.dart';
import 'notification_service.dart';

/// How long each "remind me later" button on a dose waits.
const medicineSnoozes = {
  NotificationService.actionMedicineSnooze: Duration(minutes: 10),
  NotificationService.actionMedicineSnoozeHour: Duration(hours: 1),
};

/// Whether [actionId] is a button on a dose notification.
bool isMedicineAction(String actionId) =>
    actionId == NotificationService.actionMedicineTaken ||
    medicineSnoozes.containsKey(actionId);

/// Answers a dose from its notification: Taken, or remind again later.
/// Returns false when the payload names no dose.
Future<bool> applyMedicineAction(
  AppDatabase db,
  String actionId,
  String? payload, {
  Future<void> Function(AppDatabase db)? resync,
}) async {
  final query = Uri.tryParse(payload ?? '')?.queryParameters ?? const {};
  // Doses due together come as one alert and are answered together.
  final ids = [
    for (final part in (query['logIds'] ?? query['logId'] ?? '').split(','))
      ?int.tryParse(part.trim()),
  ];
  if (ids.isEmpty || !isMedicineAction(actionId)) return false;
  final medicines = MedicineService(db);
  if (actionId == NotificationService.actionMedicineTaken) {
    await medicines.setDoses(ids, true);
  } else {
    for (final id in ids) {
      await medicines.snoozeDose(id, duration: medicineSnoozes[actionId]!);
    }
  }
  await (resync ?? (db) => DoseAlarmSync.device(db).sync())(db);
  return true;
}

/// A dose button tapped while Ascent is closed runs in a fresh background
/// isolate: open the database there, answer the dose, re-arm the alarms
/// and close it again. Without this the tap was lost.
Future<void> applyMedicineActionWhileClosed(
  String actionId,
  String? payload,
) async {
  DartPluginRegistrant.ensureInitialized();
  final db = AppDatabase();
  try {
    await NotificationService.instance.initialize();
    await applyMedicineAction(db, actionId, payload);
  } finally {
    await db.close();
  }
}
