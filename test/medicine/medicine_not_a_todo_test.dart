import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ascent/core/ai/riya_capabilities.dart';
import 'package:ascent/core/ai/riya_workspace_actions.dart';
import 'package:ascent/core/database/app_database.dart';

void main() {
  test('Jarvis lists real tasks and sums up doses in one line', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final now = DateTime(2026, 12, 6, 12);
    Future<void> add(String title, {DateTime? done}) => db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: title,
        plannedDate: Value(DateTime(2026, 12, 6, 8)),
        actualCompletedDate: Value(done),
      ),
    );
    await add('Call mom');
    await add('Iron (medicine) (1 tablet) — 8:00 AM', done: now);
    await add('Iron (medicine) (1 tablet) — 8:00 PM');

    final result = await RiyaWorkspaceActions(
      db,
      () => now,
    ).run(const RiyaCommand('tasks.list', {'scope': 'today'}));

    expect(result.records, hasLength(1));
    expect(result.message, contains('Call mom'));
    expect(result.message, isNot(contains('(medicine)')));
    expect(result.message, contains('Medicine: 1 of 2 doses taken.'));
    expect(result.options, contains('What are my medicines today?'));
  });

  test('no dose line when the day has no medicine', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final now = DateTime(2026, 12, 6, 12);
    await db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: 'Call mom',
        plannedDate: Value(DateTime(2026, 12, 6, 8)),
      ),
    );
    final result = await RiyaWorkspaceActions(
      db,
      () => now,
    ).run(const RiyaCommand('tasks.list', {'scope': 'today'}));
    expect(result.message, isNot(contains('Medicine:')));
  });
}
