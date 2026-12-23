import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/trip_checks.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TripCheckService service;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = TripCheckService(db);
  });
  tearDown(() => db.close());

  TripCheckRow row({
    required String id,
    required String title,
    DateTime? doneAt,
  }) => TripCheckRow(
    id: id,
    tripId: 't1',
    phase: 'bags',
    title: title,
    position: 0,
    doneAt: doneAt,
    createdAt: DateTime(2026, 12, 1),
    updatedAt: DateTime(2026, 12, 1),
  );

  test(
    'pushes open checklist items to Things on target day, dedupes, and undoes',
    () async {
      final day = DateTime(2026, 12, 19);
      final items = [
        row(id: 'c1', title: 'Pack charger'),
        row(id: 'c2', title: 'Warm jacket'),
        row(
          id: 'c3',
          title: 'Tickets downloaded',
          doneAt: DateTime(2026, 12, 18),
        ),
      ];

      final created = await service.pushToThings(
        tripName: 'Delhi',
        items: items,
        forDay: day,
      );
      expect(created.length, 2);

      var tasks = await db.select(db.taskTable).get();
      expect(
        tasks.map((t) => t.title),
        containsAll(['Delhi: Pack charger', 'Delhi: Warm jacket']),
      );
      expect(tasks.every((t) => t.plannedDate == day), isTrue);

      // Tapping twice never creates duplicates.
      final second = await service.pushToThings(
        tripName: 'Delhi',
        items: items,
        forDay: day,
      );
      expect(second, isEmpty);
      expect((await db.select(db.taskTable).get()).length, 2);

      // Undo removes exactly the pushed tasks.
      await service.removePushedTasks(created);
      expect(await db.select(db.taskTable).get(), isEmpty);
    },
  );
}
