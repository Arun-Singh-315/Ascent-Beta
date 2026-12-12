import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/medicine_service.dart';
import 'package:ascent/core/occurrences/occurrence.dart';

Medicine _med(int id, {bool active = true}) => Medicine(
  id: id,
  name: ' Iron ',
  carePlanId: null,
  purpose: '',
  dosage: '1 tablet',
  scheduledTimes: '["08:00"]',
  durationDays: 7,
  startDate: DateTime(2026, 12, 1),
  instructions: 'After food',
  type: 'tablet',
  isActive: active,
  stockCount: null,
  unitsPerDose: 1,
  system: 'allopathy',
  everyDays: 1,
  createdAt: DateTime(2026, 12, 1),
);

MedicineLog _log(int id, int med, String slot, {bool taken = false}) =>
    MedicineLog(
      id: id,
      medicineId: med,
      dateStr: '2026-12-06',
      timeSlot: slot,
      isTaken: taken,
      createdAt: DateTime(2026, 12, 1),
    );

void main() {
  group('doseOccurrences', () {
    test('one per log, earliest first, with medicine details', () {
      final out = doseOccurrences(
        [_log(2, 1, '20:00'), _log(1, 1, '08:00', taken: true)],
        {1: _med(1)},
      );
      expect(out.map((o) => o.key), ['dose_1', 'dose_2']);
      expect(out.first.title, 'Iron');
      expect(out.first.detail, '1 tablet');
      expect(out.first.at, DateTime(2026, 12, 6, 8));
      expect(out.first.done, isTrue);
      expect(out.last.open, isTrue);
    });

    test('logs without a medicine or with a bad time are left out', () {
      final out = doseOccurrences(
        [_log(1, 9, '08:00'), _log(2, 1, '25:00')],
        {1: _med(1)},
      );
      expect(out, isEmpty);
    });

    test('a stopped medicine is not open; a snooze moves the alert', () {
      final log = _log(
        1,
        1,
        '08:00',
      ).copyWith(snoozedUntil: Value(DateTime(2026, 12, 6, 8, 30)));
      final o = doseOccurrences([log], {1: _med(1, active: false)}).single;
      expect(o.open, isFalse);
      expect(o.alertAt, DateTime(2026, 12, 6, 8, 30));
    });
  });

  group('dose writes go to the log', () {
    late AppDatabase db;
    late MedicineService service;
    late int logId;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      service = MedicineService(
        db,
        syncAlerts: false,
        clock: () => DateTime(2026, 12, 6, 9),
      );
      await service.addMedicine(
        name: 'Iron',
        dosage: '1 tablet',
        scheduledTimes: ['08:00'],
        durationDays: 1,
        startDate: DateTime(2026, 12, 6),
      );
      logId = (await db.select(db.medicineLogTable).get()).single.id;
    });
    tearDown(() => db.close());

    Future<MedicineLog> log() => (db.select(
      db.medicineLogTable,
    )..where((l) => l.id.equals(logId))).getSingle();

    test('skip records the reason; unskip reopens the dose', () async {
      await service.skipDose(logId, reason: 'Fasting');
      var l = await log();
      expect(l.skipReason, 'Fasting');
      expect(l.isTaken, isTrue);

      await service.unskipDose(logId);
      l = await log();
      expect(l.skipReason, isNull);
      expect(l.isTaken, isFalse);
    });

    test('snooze is kept on the dose and cleared when taken', () async {
      await service.snoozeDose(logId);
      expect((await log()).snoozedUntil, DateTime(2026, 12, 6, 9, 30));
      await service.setDoses([logId], true);
      expect((await log()).snoozedUntil, isNull);
    });
  });
}
