import 'package:shared_preferences/shared_preferences.dart';

import '../database/app_database.dart';
import 'medicine_service.dart';

/// One-time safe pre-feed requested by Arun (24 Dec 2026):
/// four editable homeopathy medicines, 3 times a day (08:00, 14:00, 20:00),
/// 30 days, 15 min away from food.
///
/// Guarded both by a [SharedPreferences] flag and case-insensitive name lookup
/// so it never duplicates rows or touches existing medicines.
class HomeopathySeed {
  const HomeopathySeed._();

  static const prefsKey = 'ascent_homeopathy_seed_2026_12_24_v1';
  static const times = ['08:00', '14:00', '20:00'];
  static const durationDays = 30;
  static const instructions = '15 min away from food';

  static const items =
      <({String name, String dosage, String type, int unitsPerDose})>[
        (
          name: 'Homeopathy Tab 1',
          dosage: '4 tablets',
          type: 'tablet',
          unitsPerDose: 4,
        ),
        (
          name: 'Homeopathy Tab 2',
          dosage: '4 tablets',
          type: 'tablet',
          unitsPerDose: 4,
        ),
        (
          name: 'Homeopathy Drops 1',
          dosage: '15 drops',
          type: 'dilution',
          unitsPerDose: 15,
        ),
        (
          name: 'Homeopathy Drops 2',
          dosage: '20 drops',
          type: 'dilution',
          unitsPerDose: 20,
        ),
      ];

  static Future<int> runOnce({
    required AppDatabase db,
    required MedicineService medicines,
    required SharedPreferences prefs,
    DateTime? startDate,
  }) async {
    if (prefs.getBool(prefsKey) ?? false) return 0;

    final existing = await db.select(db.medicineTable).get();
    final existingNames = {
      for (final m in existing) m.name.trim().toLowerCase(),
    };
    final now = startDate ?? DateTime.now();
    final start = DateTime(now.year, now.month, now.day);

    var added = 0;
    for (final item in items) {
      if (existingNames.contains(item.name.toLowerCase())) continue;
      await medicines.addMedicine(
        name: item.name,
        dosage: item.dosage,
        scheduledTimes: times,
        durationDays: durationDays,
        startDate: start,
        instructions: instructions,
        type: item.type,
        unitsPerDose: item.unitsPerDose,
        system: 'homeopathy',
      );
      added++;
    }

    await prefs.setBool(prefsKey, true);
    return added;
  }
}
