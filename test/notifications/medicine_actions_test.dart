import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/notifications/medicine_actions.dart';
import 'package:ascent/core/notifications/notification_service.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late int logId;
  var resyncs = 0;
  Future<void> resync(AppDatabase _) async => resyncs++;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    resyncs = 0;
    final med = await db.medicineDao.insertMedicine(
      MedicineTableCompanion.insert(
        name: 'Iron',
        dosage: '1 tablet',
        scheduledTimes: '["08:00"]',
        startDate: DateTime(2026, 12, 7),
      ),
    );
    logId = await db.medicineDao.insertMedicineLog(
      MedicineLogTableCompanion.insert(
        medicineId: med,
        dateStr: '2026-12-07',
        timeSlot: '08:00',
      ),
    );
  });
  tearDown(() => db.close());

  Future<MedicineLog> log() => (db.select(
    db.medicineLogTable,
  )..where((l) => l.id.equals(logId))).getSingle();

  test(
    'Taken from the notification marks the dose and re-arms alarms',
    () async {
      final ok = await applyMedicineAction(
        db,
        NotificationService.actionMedicineTaken,
        '/medicine?logId=$logId',
        resync: resync,
      );
      expect(ok, isTrue);
      expect((await log()).isTaken, isTrue);
      expect(resyncs, 1);
    },
  );

  test('All taken answers every dose the one alert stands for', () async {
    final med = (await db.select(db.medicineTable).get()).single.id;
    final second = await db.medicineDao.insertMedicineLog(
      MedicineLogTableCompanion.insert(
        medicineId: med,
        dateStr: '2026-12-07',
        timeSlot: '08:05',
      ),
    );
    await applyMedicineAction(
      db,
      NotificationService.actionMedicineTaken,
      '/medicine?logIds=$logId,$second&logId=$logId',
      resync: resync,
    );
    final logs = await db.select(db.medicineLogTable).get();
    expect(logs.every((l) => l.isTaken), isTrue);
  });

  test('10 min and 1 hour later push the dose back by that much', () async {
    for (final (action, minutes) in [
      (NotificationService.actionMedicineSnooze, 10),
      (NotificationService.actionMedicineSnoozeHour, 60),
    ]) {
      final before = DateTime.now();
      await applyMedicineAction(
        db,
        action,
        '/medicine?logId=$logId',
        resync: resync,
      );
      final until = (await log()).snoozedUntil!;
      expect(
        until.difference(before).inMinutes,
        inInclusiveRange(minutes - 1, minutes),
      );
      expect((await log()).isTaken, isFalse);
    }
  });

  test('no dose in the payload: nothing happens', () async {
    expect(
      await applyMedicineAction(
        db,
        NotificationService.actionMedicineTaken,
        '/medicine',
        resync: resync,
      ),
      isFalse,
    );
    expect(resyncs, 0);
  });
}
