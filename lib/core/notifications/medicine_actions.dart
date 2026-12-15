import 'dart:ui';

import '../database/app_database.dart';
import '../medicine/medicine_service.dart';
import '../occurrences/dose_alarm_sync.dart';
import 'notification_service.dart';

/// Whether [actionId] answers a dose from its notification.
bool isMedicineAction(String actionId) =>
    actionId == NotificationService.actionMedicineTaken;

/// The doses a notification's [payload] is about.
List<int> doseIdsIn(String? payload) {
  final query = Uri.tryParse(payload ?? '')?.queryParameters ?? const {};
  return [
    for (final part in (query['logIds'] ?? query['logId'] ?? '').split(','))
      ?int.tryParse(part.trim()),
  ];
}

/// "Later" on a dose: every dose of that alert comes back in [wait].
Future<void> remindDosesLater(
  AppDatabase db,
  List<int> ids,
  Duration wait, {
  Future<void> Function(AppDatabase db)? resync,
}) async {
  final medicines = MedicineService(db);
  for (final id in ids) {
    await medicines.snoozeDose(id, duration: wait);
  }
  await (resync ?? (db) => DoseAlarmSync.device(db).sync())(db);
}

/// Taken (or All taken) from a dose notification: doses due together come
/// as one alert and are answered together. Returns false when the payload
/// names no dose.
Future<bool> applyMedicineAction(
  AppDatabase db,
  String actionId,
  String? payload, {
  Future<void> Function(AppDatabase db)? resync,
}) async {
  final ids = doseIdsIn(payload);
  if (ids.isEmpty || !isMedicineAction(actionId)) return false;
  await MedicineService(db).setDoses(ids, true);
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
