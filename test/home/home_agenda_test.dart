import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/home/widgets/home_calendar.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('medicine doses fold into one line on the week card', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final day = DateTime(2026, 11, 30, 9);
    final ids = <int>[];
    for (var i = 0; i < 6; i++) {
      ids.add(
        await db.taskDao.insertTask(
          TaskTableCompanion.insert(title: 'Dose $i', plannedDate: Value(day)),
        ),
      );
    }
    await db.taskDao.insertTask(
      TaskTableCompanion.insert(title: 'Call mom', plannedDate: Value(day)),
    );
    final tasks = await db.select(db.taskTable).get();
    final agenda = homeAgendaFor(
      day,
      reminders: const [],
      tasks: tasks,
      thoughts: const [],
      medicineTaskIds: ids.toSet(),
    );
    expect(agenda.map((e) => e.title), [
      'Medicine · 6 of 6 doses left',
      'Call mom',
    ]);
  });
}
