import 'dart:io';

import 'package:ascent/core/buddy/buddy_plan_writer.dart';
import 'package:ascent/core/buddy/day_state.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('updating from 39 adds day records and keeps every plan', () async {
    final dir = await Directory.systemTemp.createTemp('ascent_v39');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/db.sqlite');

    // A database as version 39 left it: plans, but no day_states.
    final old = AppDatabase.forTesting(NativeDatabase(file));
    await BuddyPlanWriter(old).add({
      'title': 'Your evening',
      'items': [
        {'title': 'Call mom', 'date': '2026-12-09', 'time': '20:00'},
      ],
    });
    await old.customStatement('DROP TABLE day_states');
    await old.customStatement('PRAGMA user_version = 39');
    await old.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect(
      (await db.select(db.buddyPlanTable).get()).single.title,
      'Your evening',
    );
    expect((await db.select(db.taskTable).get()).single.title, 'Call mom');
    expect(await db.select(db.dayStateTable).get(), isEmpty);
    await DayStates(db).record(DateTime(2026, 12, 9), DayKind.fever);
    expect((await db.select(db.dayStateTable).get()).single.kind, 'fever');
  });
}
