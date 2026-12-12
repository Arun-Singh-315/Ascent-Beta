import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/services/reminder_actions.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<int> add(DateTime at, String? rule) => db.reminderDao.insertReminder(
    ReminderTableCompanion.insert(
      title: 'Pay SIP',
      scheduledAt: at,
      repeatRule: Value(rule),
    ),
  );
  Future<Reminder> get(int id) async =>
      (await db.reminderDao.getReminderById(id))!;

  test(
    'Done on a monthly SIP moves it to next month; Undo brings it back',
    () async {
      final at = DateTime(2026, 12, 10, 10);
      final id = await add(at, 'monthly:10');
      final actions = ReminderActions(db, sync: (_) async {});
      final before = await actions.complete(
        id,
        now: DateTime(2026, 12, 10, 11),
      );
      var r = await get(id);
      expect((r.isActive, r.scheduledAt), (true, DateTime(2027, 1, 10, 10)));
      await actions.undoCompletion(before!);
      r = await get(id);
      expect(r.scheduledAt, at);
    },
  );

  test('a one-off reminder still ends when done', () async {
    final id = await add(DateTime(2026, 12, 10, 10), null);
    await ReminderActions(db, sync: (_) async {}).complete(id);
    expect((await get(id)).isActive, isFalse);
  });

  test(
    'a repeating one missed on an earlier day rolls to its next time',
    () async {
      final weekly = await add(DateTime(2026, 12, 3, 9), 'weekly:4');
      final today = await add(DateTime(2026, 12, 12, 8), 'daily');
      final moved = await rollRepeatingReminders(
        db,
        DateTime(2026, 12, 12, 20),
      );
      expect(moved, 1);
      expect((await get(weekly)).scheduledAt, DateTime(2026, 12, 17, 9));
      // Today's own is left alone (it may still be done today).
      expect((await get(today)).scheduledAt, DateTime(2026, 12, 12, 8));
    },
  );
}
