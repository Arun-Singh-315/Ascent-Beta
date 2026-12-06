import 'package:drift/native.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/medicine_service.dart';

void main() {
  late AppDatabase db;
  late MedicineService service;
  final now = DateTime(2027, 1, 31, 10);
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = MedicineService(db, syncAlerts: false, clock: () => now);
  });
  tearDown(() async => db.close());
  Future<int> create() => service.addMedicine(
    name: 'User schedule',
    dosage: '1 tablet',
    scheduledTimes: ['08:00', '20:00'],
    durationDays: 3,
    startDate: DateTime(2027, 1, 31),
  );
  test(
    'Invalid schedules and mid-generation failures roll back every related row',
    () async {
      await expectLater(
        service.addMedicine(
          name: 'Test',
          dosage: '1',
          scheduledTimes: ['25:00'],
          durationDays: 3,
          startDate: now,
        ),
        throwsArgumentError,
      );
      await db.customStatement(
        "CREATE TRIGGER fail_dose BEFORE INSERT ON medicine_logs BEGIN SELECT RAISE(ABORT, 'disk failure'); END;",
      );
      await expectLater(create(), throwsA(anything));
      expect(await db.select(db.medicineTable).get(), isEmpty);
      expect(await db.select(db.medicineLogTable).get(), isEmpty);
      expect(await db.select(db.taskTable).get(), isEmpty);
      expect(await db.select(db.reminderTable).get(), isEmpty);
    },
  );
  test(
    'Editing preserves taken evidence and historical slots, replacing only future pending doses',
    () async {
      final id = await create();
      final logs = await db.medicineDao.watchLogsForMedicine(id).first;
      final taken = logs.firstWhere(
        (l) => l.dateStr == '2027-02-01' && l.timeSlot == '08:00',
      );
      await service.toggleDose(taken.id, true);
      final takenAt = (await db.medicineDao.watchLogsForMedicine(id).first)
          .firstWhere((l) => l.id == taken.id)
          .takenAt;
      await service.updateMedicine(
        id,
        name: 'Renamed',
        scheduledTimes: ['09:00'],
        durationDays: 4,
      );
      final next = await db.medicineDao.watchLogsForMedicine(id).first;
      expect(
        next.any((l) => l.id == logs.first.id),
        true,
      ); // Historical missed slot.
      final preserved = next.firstWhere((l) => l.id == taken.id);
      expect(preserved.takenAt, takenAt);
      expect(
        next
            .where((l) => !l.isTaken && l.dateStr.compareTo('2027-02-01') >= 0)
            .map((l) => l.timeSlot)
            .toSet(),
        {'09:00'},
      );
      expect((await db.select(db.medicineTable).get()), hasLength(1));
    },
  );
  test(
    'Unchanged schedule metadata edits retain IDs; dose logging is idempotent and reversible',
    () async {
      final id = await create();
      final initial = await db.medicineDao.watchLogsForMedicine(id).first;
      await service.updateMedicine(
        id,
        name: 'New label',
        scheduledTimes: ['20:00', '08:00'],
        durationDays: 3,
        startDate: DateTime(2027, 1, 31),
      );
      expect(
        (await db.medicineDao.watchLogsForMedicine(id).first).map((l) => l.id),
        initial.map((l) => l.id),
      );
      final log = initial.last;
      await service.toggleDose(log.id, true);
      final timestamp =
          (await db.medicineDao.watchLogsForMedicine(id).first).last.takenAt;
      await service.toggleDose(log.id, true);
      expect(
        (await db.medicineDao.watchLogsForMedicine(id).first).last.takenAt,
        timestamp,
      );
      await service.toggleDose(log.id, false);
      final reopened =
          (await db.medicineDao.watchLogsForMedicine(id).first).last;
      expect(reopened.isTaken, false);
      expect(reopened.takenAt, isNull);
    },
  );
  test('A blocked old mirror to-do rolls back dose evidence', () async {
    final id = await create();
    // Doses made before the occurrence engine still have a mirror to-do.
    final mirror = await db.taskDao.insertTask(
      TaskTableCompanion.insert(title: 'User schedule (medicine) (1 tablet)'),
    );
    final dose = (await db.select(db.medicineLogTable).get()).last;
    await (db.update(db.medicineLogTable)..where((l) => l.id.equals(dose.id)))
        .write(MedicineLogTableCompanion(linkedTaskId: Value(mirror)));
    await db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: 'Unfinished linked step',
        parentTaskId: Value(mirror),
      ),
    );
    expect(id, isPositive);
    await expectLater(service.toggleDose(dose.id, true), throwsStateError);
    final unchanged = await (db.select(
      db.medicineLogTable,
    )..where((l) => l.id.equals(dose.id))).getSingle();
    expect(unchanged.isTaken, false);
    expect(unchanged.takenAt, isNull);
    expect((await db.taskDao.getTaskById(mirror))!.actualCompletedDate, isNull);
  });
  test(
    'Failed edit preserves original catalog and projections; deletion has durable cancellation',
    () async {
      final id = await create();
      final before = await db.medicineDao.watchLogsForMedicine(id).first;
      await db.customStatement(
        "CREATE TRIGGER fail_new_dose BEFORE INSERT ON medicine_logs BEGIN SELECT RAISE(ABORT, 'disk failure'); END;",
      );
      await expectLater(
        service.updateMedicine(id, name: 'Failed', scheduledTimes: ['21:00']),
        throwsA(anything),
      );
      expect((await db.medicineDao.getMedicineById(id))!.name, 'User schedule');
      expect(
        (await db.medicineDao.watchLogsForMedicine(id).first).map((l) => l.id),
        before.map((l) => l.id),
      );
      expect(await db.select(db.aiCommandTable).get(), isEmpty);
      await service.deleteMedicine(id);
      expect(await db.select(db.medicineTable).get(), isEmpty);
      expect(await db.select(db.medicineLogTable).get(), isEmpty);
      expect(await db.select(db.taskTable).get(), isEmpty);
      expect(await db.select(db.reminderTable).get(), isEmpty);
    },
  );
}
