import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/medicine_service.dart';

void main() {
  group('MedicineService.reminderTitle', () {
    test('joins name, dose and instructions', () {
      expect(
        MedicineService.reminderTitle(
          'Dolo 650',
          '650 mg tablet',
          'After food',
        ),
        'Time for Dolo 650 (650 mg tablet) · After food',
      );
    });

    test('no stray separator when instructions are empty', () {
      expect(
        MedicineService.reminderTitle('Homeopathy', 'Tablet · 4', '  '),
        'Time for Homeopathy (Tablet · 4)',
      );
    });

    test('no empty brackets when dose is empty', () {
      expect(
        MedicineService.reminderTitle('Vitamin D', '', ''),
        'Time for Vitamin D',
      );
    });
  });

  test('dose reminders are recognised with and without instructions', () {
    for (final title in [
      'Time for Iron (1 tablet) · After food',
      'Time for Homeopathy (Tablet · 4)',
      MedicineService.reminderTitle('Vitamin D', '1 drop', ''),
    ]) {
      expect(MedicineService.isDoseReminder(title, 7), isTrue, reason: title);
    }
    expect(
      MedicineService.isDoseReminder('Time for Iron (1 tablet)', null),
      isFalse,
    );
    expect(MedicineService.isDoseReminder('Call mom', 3), isFalse);
  });

  test(
    'old titles ending in " ·" are tidied when the database opens',
    () async {
      final dir = await Directory.systemTemp.createTemp('ascent_title_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db.sqlite');

      final first = AppDatabase.forTesting(NativeDatabase(file));
      await first.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: 'Time for Homeopathy (Tablet · 4) ·',
          scheduledAt: DateTime(2026, 12, 6, 8),
          isActive: const Value(true),
        ),
      );
      await first.close();

      final second = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(second.close);
      final rows = await second.select(second.reminderTable).get();
      expect(rows.single.title, 'Time for Homeopathy (Tablet · 4)');
    },
  );
}
