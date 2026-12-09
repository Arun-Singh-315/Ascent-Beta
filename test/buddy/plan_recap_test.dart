import 'package:ascent/core/buddy/buddy_plan_writer.dart';
import 'package:ascent/core/buddy/buddy_plans.dart';
import 'package:ascent/core/buddy/local_planner.dart';
import 'package:ascent/core/buddy/plan_alert_actions.dart';
import 'package:ascent/core/buddy/plan_alerts.dart';
import 'package:ascent/core/buddy/buddy_plan.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _todo(String title, String time, int minutes) => {
  'kind': 'todo',
  'title': title,
  'date': '2026-12-09',
  'time': time,
  'minutes': minutes,
};

void main() {
  late AppDatabase db;
  late BuddyPlans store;
  var now = DateTime(2026, 12, 9, 17);
  setUp(() async {
    now = DateTime(2026, 12, 9, 17);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = BuddyPlans(db, clock: () => now);
    await BuddyPlanWriter(db, clock: () => now).add({
      'title': 'Your evening',
      'items': [_todo('Gym', '18:00', 60), _todo('DSA', '19:00', 60)],
    });
  });
  tearDown(() => db.close());

  Future<LivePlan> live() async {
    final rows = await store.between(
      DateTime(2026, 12, 9),
      DateTime(2026, 12, 10),
    );
    return store.live(rows.single);
  }

  Future<void> done(int id) =>
      (db.update(db.taskTable)..where((t) => t.id.equals(id))).write(
        TaskTableCompanion(actualCompletedDate: Value(now)),
      );

  test('a recap after the plan ends says how it went', () async {
    var p = await live();
    var recap = planRecap(p, now)!;
    expect(recap.at, DateTime(2026, 12, 9, 20, 15));
    expect(recap.title, 'Your evening: 0 of 2 done');
    expect(
      recap.body,
      'Gym and DSA are still open. Move them to tomorrow, or plan tomorrow '
      'fresh.',
    );
    expect(recap.actions, [planActionTomorrow, planActionCarry]);
    await done(p.steps.first.taskId!);
    await done(p.steps.last.taskId!);
    p = await live();
    recap = planRecap(p, now)!;
    expect(recap.body, 'All of it. Nice work. Want to plan tomorrow?');
    expect(recap.actions, [planActionTomorrow]);
    expect(planRecap(p, DateTime(2026, 12, 9, 21)), isNull);
    expect(planTomorrowRoute, '/buddy?prompt=Plan+tomorrow');
  });

  test('Move the rest sends what is open to tomorrow, same time', () async {
    final p = await live();
    await done(p.steps.first.taskId!);
    now = DateTime(2026, 12, 9, 20, 15);
    final note = await applyPlanAction(
      db,
      planActionCarry,
      planRecap(p, DateTime(2026, 12, 9, 17))!.payload,
      clock: () => now,
    );
    expect(note, 'Moved DSA to tomorrow.');
    final dsa = await db.taskDao.getTaskById(p.steps.last.taskId!);
    expect(dsa!.plannedDate, DateTime(2026, 12, 10, 19));
    final after = await live();
    expect((after.done, after.total), (1, 1));
  });

  test('Buddy learns lengths and how plans went', () async {
    now = DateTime(2026, 12, 9, 22);
    expect(await store.usualLengths(), {'gym': 60, 'dsa': 60});
    final p = await live();
    await applyPlanAction(
      db,
      planActionSkip,
      planAlerts([p], DateTime(2026, 12, 9, 17)).first.payload,
      clock: () => DateTime(2026, 12, 9, 17, 50),
    );
    expect(await store.lessons(), [
      'Your evening (Wed 9 Dec): 0 of 1 done; skipped Gym',
    ]);
    // The planner on the phone uses the learned length.
    final planner = LocalPlanner(
      now: DateTime(2026, 12, 10, 9),
      request: 'Plan my day: gym, read',
      lengths: await store.usualLengths(),
    );
    final items = planItems(planner.plan!);
    expect(items.first['minutes'], 60);
    expect(items.last['minutes'], 30);
  });
}
