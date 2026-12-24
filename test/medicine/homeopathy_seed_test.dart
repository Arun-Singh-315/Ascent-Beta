import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/homeopathy_seed.dart';
import 'package:ascent/core/medicine/medicine_service.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late MedicineService medicines;
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    medicines = MedicineService(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('seeds 4 homeopathy medicines 3x daily and never duplicates', () async {
    // Existing medicine must stay untouched.
    await medicines.addMedicine(
      name: 'Existing Vitamin',
      dosage: '1 tablet',
      scheduledTimes: ['09:00'],
      durationDays: 10,
      startDate: DateTime(2026, 12, 24),
    );

    final added1 = await HomeopathySeed.runOnce(
      db: db,
      medicines: medicines,
      prefs: prefs,
      startDate: DateTime(2026, 12, 24),
    );
    expect(added1, 4);

    final all = await db.select(db.medicineTable).get();
    expect(all, hasLength(5));

    final homeo = all.where((m) => m.system == 'homeopathy').toList();
    expect(homeo, hasLength(4));
    expect(
      homeo.map((m) => '${m.name}|${m.dosage}|${m.type}|${m.unitsPerDose}'),
      [
        'Homeopathy Tab 1|4 tablets|tablet|4',
        'Homeopathy Tab 2|4 tablets|tablet|4',
        'Homeopathy Drops 1|15 drops|dilution|15',
        'Homeopathy Drops 2|20 drops|dilution|20',
      ],
    );
    for (final m in homeo) {
      expect(m.scheduledTimes, '["08:00","14:00","20:00"]');
      expect(m.durationDays, 30);
      expect(m.instructions, '15 min away from food');
      expect(m.isActive, isTrue);
    }

    // 10 (existing) + 4 * 3 * 30 = 370 dose log rows.
    final logs = await db.select(db.medicineLogTable).get();
    expect(logs, hasLength(370));

    // Re-running with flag set does nothing.
    expect(
      await HomeopathySeed.runOnce(
        db: db,
        medicines: medicines,
        prefs: prefs,
        startDate: DateTime(2026, 12, 24),
      ),
      0,
    );

    // Re-running even if prefs flag is cleared does not duplicate by name.
    await prefs.remove(HomeopathySeed.prefsKey);
    expect(
      await HomeopathySeed.runOnce(
        db: db,
        medicines: medicines,
        prefs: prefs,
        startDate: DateTime(2026, 12, 24),
      ),
      0,
    );
    expect(await db.select(db.medicineTable).get(), hasLength(5));
  });
}
