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
  late List<DoseMoment> moments;
  late List<DoseMoment> nudges;
  late List<int> cancelled;
  final now = DateTime(2026, 12, 6, 7);

  DoseAlarmSync sync() => DoseAlarmSync(
    db,
    enabled: () async => true,
    pending: () async => {...onPhone},
    schedule: (m) async {
      if (m.nudge == 0) {
        moments.add(m);
        scheduled.addAll(m.doses);
      } else {
        nudges.add(m);
      }
      onPhone.add(DoseAlarmSync.momentId(m));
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
    moments = [];
    nudges = [];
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
    final ids = [for (final o in scheduled) o.sourceId];
    expect(ids, isNot(contains(logs[0].id)));
    expect(ids, isNot(contains(logs[1].id)));
    // The snoozed dose rings two days on (and the 8 am alert that day,
    // which now lists it as still open, is rebuilt too).
    expect(
      scheduled.firstWhere((o) => o.sourceId == logs[2].id).alertAt,
      now.add(const Duration(days: 2)),
    );

    await medicines.unskipDose(logs[1].id);
    scheduled.clear();
    await sync().sync();
    expect([for (final o in scheduled) o.sourceId], contains(logs[1].id));
  });

  test('doses due together ring once, naming what was missed', () async {
    for (final (name, at) in [
      ('Dolo', '20:00'),
      ('Vitamin D', '20:00'),
      ('Iron', '20:05'),
      ('Zinc', '09:00'),
    ]) {
      await medicines.addMedicine(
        name: name,
        dosage: '1 tablet',
        scheduledTimes: [at],
        durationDays: 1,
        startDate: DateTime(2026, 12, 6),
      );
    }
    await sync().sync();
    // 9 am alone, then one alert at 8 pm for three doses.
    expect([for (final m in moments) m.doses.length], [1, 3]);
    final evening = moments.last;
    expect(doseCopy(evening).title, 'Time for your 3 medicines');
    expect(evening.missed.single.title, 'Zinc');
    expect(
      doseCopy(evening).body,
      'Dolo · 1 tablet\nVitamin D · 1 tablet\nIron · 1 tablet\n'
      'Still open: Zinc 9:00 am',
    );
    // Zinc taken: the 8 pm alert is rebuilt without it.
    final zinc = (await db.select(db.medicineLogTable).get()).firstWhere(
      (l) => l.timeSlot == '09:00',
    );
    await medicines.setDoses([zinc.id], true);
    moments.clear();
    await sync().sync();
    expect(moments.single.missed, isEmpty);
  });

  test('a dose not taken reminds once more at 20 min; off stays off', () async {
    await addIron(days: 1);
    await sync().sync();
    expect(
      [for (final m in nudges) m.at],
      [DateTime(2026, 12, 6, 8, 20), DateTime(2026, 12, 6, 20, 20)],
    );
    expect(doseCopy(nudges.first).title, 'Did you take Iron?');
    expect(doseCopy(nudges.first).body, startsWith('It was due at 8:00 am'));
    // Taken: its follow-ups are taken back too.
    final morning = (await db.select(db.medicineLogTable).get()).firstWhere(
      (l) => l.timeSlot == '08:00',
    );
    await medicines.setDoses([morning.id], true);
    await sync().sync();
    expect(onPhone, isNot(contains(DoseAlarmSync.nudgeId(morning.id, 1))));
    // Turned off: no follow-ups at all.
    (await SharedPreferences.getInstance()).setBool(
      DoseAlarmSync.keepRemindingKey,
      false,
    );
    await sync().sync();
    expect(onPhone.where((id) => id >= DoseAlarmSync.nudgeBase), isEmpty);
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

  test(
    'categorizes Care Plan names (Heart, BP, Cholesterol) in notifications',
    () async {
      final heartId = await db
          .into(db.carePlanTable)
          .insert(CarePlanTableCompanion.insert(title: 'Heart'));
      final bpId = await db
          .into(db.carePlanTable)
          .insert(CarePlanTableCompanion.insert(title: 'BP'));
      final cholId = await db
          .into(db.carePlanTable)
          .insert(CarePlanTableCompanion.insert(title: 'Cholesterol'));

      for (final (name, dose, planId) in [
        ('Aspirin', '75 mg', heartId),
        ('Telmisartan', '40 mg', bpId),
        ('Rosuvastatin', '10 mg', cholId),
      ]) {
        final mId = await medicines.addMedicine(
          name: name,
          dosage: dose,
          scheduledTimes: const ['08:00'],
          durationDays: 1,
          startDate: DateTime(2026, 12, 6),
        );
        await (db.update(db.medicineTable)..where((m) => m.id.equals(mId)))
            .write(MedicineTableCompanion(carePlanId: Value(planId)));
      }

      await sync().sync();
      final morning = moments.single;
      final copy = doseCopy(morning);
      expect(copy.title, 'Heart, BP +1 · 3 medicines');
      expect(copy.summary, 'Care · Heart, BP +1 · 8:00 am');
      expect(copy.body, contains('[Heart] Aspirin · 75 mg'));
      expect(copy.body, contains('[BP] Telmisartan · 40 mg'));
      expect(copy.body, contains('[Cholesterol] Rosuvastatin · 10 mg'));
    },
  );
}
