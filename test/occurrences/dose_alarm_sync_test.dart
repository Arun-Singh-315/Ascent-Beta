import 'dart:io';

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/medicine_service.dart';
import 'package:ascent/core/occurrences/dose_alarm_sync.dart';
import 'package:ascent/core/occurrences/occurrence.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late MedicineService medicines;
  late Set<int> onPhone;
  late List<Occurrence> scheduled;
  late List<int> cancelled;
  final now = DateTime(2026, 12, 6, 7);

  DoseAlarmSync sync() => DoseAlarmSync(
    db,
    enabled: () async => true,
    pending: () async => {...onPhone},
    schedule: (o) async {
      scheduled.add(o);
      onPhone.add(DoseAlarmSync.alarmId(o.sourceId));
      return true;
    },
    cancel: (id) async {
      cancelled.add(id);
      onPhone.remove(id);
      return true;
    },
    prefs: SharedPreferences.getInstance,
    clock: () => now,
  );

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    medicines = MedicineService(db, syncAlerts: false, clock: () => now);
    onPhone = {};
    scheduled = [];
    cancelled = [];
  });
  tearDown(() => db.close());

  Future<int> addIron({int days = 3}) => medicines.addMedicine(
    name: 'Iron',
    dosage: '1 tablet',
    scheduledTimes: const ['08:00', '20:00'],
    durationDays: days,
    startDate: DateTime(2026, 12, 6),
  );

  test('a new schedule makes logs only, no to-dos or reminders', () async {
    await addIron();
    expect(await db.select(db.medicineLogTable).get(), hasLength(6));
    expect(await db.select(db.taskTable).get(), isEmpty);
    expect(await db.select(db.reminderTable).get(), isEmpty);
  });

  test('each open dose ahead gets one alarm, and only once', () async {
    await addIron();
    await sync().sync();
    expect(scheduled, hasLength(6));
    expect(scheduled.first.at, DateTime(2026, 12, 6, 8));

    await sync().sync();
    expect(scheduled, hasLength(6), reason: 'unchanged alarms stay put');
  });

  test('taken, skipped and snoozed doses update their alarm', () async {
    await addIron();
    await sync().sync();
    final logs = await (db.select(
      db.medicineLogTable,
    )..orderBy([(l) => OrderingTerm.asc(l.id)])).get();

    await medicines.setDoses([logs[0].id], true);
    await medicines.skipDose(logs[1].id, reason: 'Fasting');
    await medicines.snoozeDose(logs[2].id, duration: const Duration(days: 2));
    scheduled.clear();
    await sync().sync();

    expect(
      cancelled,
      containsAll([
        DoseAlarmSync.alarmId(logs[0].id),
        DoseAlarmSync.alarmId(logs[1].id),
      ]),
    );
    expect(scheduled.single.sourceId, logs[2].id);
    expect(scheduled.single.alertAt, now.add(const Duration(days: 2)));

    await medicines.unskipDose(logs[1].id);
    scheduled.clear();
    await sync().sync();
    expect(scheduled.single.sourceId, logs[1].id);
  });

  test('stopping a medicine cancels its alarms', () async {
    final id = await addIron();
    await sync().sync();
    await medicines.updateMedicine(id, active: false);
    await sync().sync();
    expect(onPhone.where(DoseAlarmSync.isDoseAlarm), isEmpty);
  });

  test('alarms wiped by a cancel-all come back', () async {
    await addIron();
    await sync().sync();
    onPhone.clear();
    scheduled.clear();
    await sync().sync();
    expect(scheduled, hasLength(6));
  });

  test('only the coming week is scheduled', () async {
    await addIron(days: 30);
    await sync().sync();
    expect(
      scheduled.every((o) => !o.alertAt.isAfter(now.add(DoseAlarmSync.window))),
      isTrue,
    );
    expect(scheduled, hasLength(14));
  });

  test('migration 37 switches old mirror reminders off', () async {
    final dir = await Directory.systemTemp.createTemp('dose_m37');
    final file = File('${dir.path}/db.sqlite');
    var legacy = AppDatabase.forTesting(NativeDatabase(file));
    try {
      final med = await legacy.medicineDao.insertMedicine(
        MedicineTableCompanion.insert(
          name: 'Iron',
          dosage: '1 tablet',
          scheduledTimes: '["08:00"]',
          durationDays: const Value(1),
          startDate: DateTime(2026, 12, 6),
        ),
      );
      final mirror = await legacy.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: 'Time for Iron (1 tablet)',
          scheduledAt: DateTime(2026, 12, 6, 8),
        ),
      );
      final own = await legacy.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: 'Call the clinic',
          scheduledAt: DateTime(2026, 12, 6, 9),
        ),
      );
      await legacy.medicineDao.insertMedicineLog(
        MedicineLogTableCompanion.insert(
          medicineId: med,
          dateStr: '2026-12-06',
          timeSlot: '08:00',
          linkedReminderId: Value(mirror),
        ),
      );
      await legacy.customStatement('PRAGMA user_version = 36');
      await legacy.close();

      legacy = AppDatabase.forTesting(NativeDatabase(file));
      final m = (await legacy.reminderDao.getReminderById(mirror))!;
      expect(m.isActive, isFalse);
      expect(m.alertSyncPending, isTrue);
      expect((await legacy.reminderDao.getReminderById(own))!.isActive, isTrue);
    } finally {
      await legacy.close();
      await dir.delete(recursive: true);
    }
  });
}
