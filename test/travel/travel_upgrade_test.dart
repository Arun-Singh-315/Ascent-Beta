import 'dart:io';

import 'package:ascent/core/database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// What each update added, so an older phone can be rebuilt exactly.
const _added = {
  42: [
    'trip_bookings',
    'trip_booking_seats',
    'trip_booking_files',
    'trip_stops',
  ],
  43: ['trip_plans'],
  44: ['trip_checks'],
  45: ['trip_points'],
  46: ['trip_days'],
};

void main() {
  for (final version in [38, 39, 41, 42, 43, 44, 45]) {
    test('updating from $version works and keeps the trips', () async {
      final dir = await Directory.systemTemp.createTemp('ascent_v$version');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db.sqlite');
      final old = AppDatabase.forTesting(NativeDatabase(file));
      await old.customStatement(
        "INSERT INTO trips (id, name, created_at, updated_at) "
        "VALUES ('t', 'Goa', 0, 0)",
      );
      final names = [
        for (final r
            in await old
                .customSelect(
                  "SELECT name FROM sqlite_master WHERE type='table'",
                )
                .get())
          r.read<String>('name'),
      ];
      for (final e in _added.entries) {
        if (e.key <= version) continue;
        for (final t in e.value) {
          expect(names, contains(t));
          await old.customStatement('DROP TABLE $t');
        }
      }
      if (version < 40) await old.customStatement('DROP TABLE day_states');
      if (version == 42) {
        for (final c in ['start_min', 'minutes', 'must']) {
          await old.customStatement('ALTER TABLE trip_stops DROP COLUMN $c');
        }
      }
      for (final (t, c) in [
        ('trip_expenses', 'detail'),
        ('trip_expenses', 'money_id'),
        ('trip_people', 'upi'),
      ]) {
        await old.customStatement('ALTER TABLE $t DROP COLUMN $c');
      }
      await old.customStatement('PRAGMA user_version = $version');
      await old.close();

      final db = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(db.close);
      expect((await db.select(db.tripTable).get()).single.name, 'Goa');
      expect(await db.select(db.bookingTable).get(), isEmpty);
      expect(await db.select(db.tripStopTable).get(), isEmpty);
      expect(await db.select(db.tripPlanTable).get(), isEmpty);
      expect(await db.select(db.tripCheckTable).get(), isEmpty);
      expect(await db.select(db.tripPointTable).get(), isEmpty);
      expect(await db.select(db.tripDayTable).get(), isEmpty);
      expect(await db.select(db.tripExpenseTable).get(), isEmpty);
      expect(await db.select(db.tripPersonTable).get(), isEmpty);
    });
  }
}
