import 'package:ascent/core/buddy/buddy_plan_writer.dart';
import 'package:ascent/core/buddy/buddy_plans.dart';
import 'package:ascent/core/buddy/plan_book.dart';
import 'package:ascent/core/buddy/plan_days.dart';
import 'package:ascent/core/buddy/plan_progress.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  var now = DateTime(2026, 12, 14, 8); // Monday morning
  BuddyPlans store() => BuddyPlans(db, clock: () => now);
  DateTime at(int d, int h, [int m = 0]) => DateTime(2026, 12, d, h, m);

  setUp(() {
    now = DateTime(2026, 12, 14, 8);
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> finishTask(int id) =>
      (db.update(db.taskTable)..where((t) => t.id.equals(id))).write(
        TaskTableCompanion(actualCompletedDate: Value(now)),
      );

  Future<String> add() async {
    const date = '2026-12-14';
    final r = await BuddyPlanWriter(db, clock: () => now).add({
      'title': 'Mornings',
      'items': [
        {'title': 'Stretch', 'date': date, 'time': '09:00', 'minutes': 15},
        {'title': 'Revise', 'date': date, 'time': '09:15', 'minutes': 30},
        {'title': 'Standup', 'date': date, 'time': '11:00', 'minutes': 15},
        {'title': 'Read', 'date': date, 'time': '11:15', 'minutes': 20},
      ],
    });
    return r['plan'] as String;
  }

  Future<LivePlan> live(String id) async => (await store().page(id))!.live;
  Future<List<(String, DateTime?)>> day(String id) async => [
    for (final s in (await live(id)).steps) (s.title, s.at),
  ];

  test(
    'a plan runs for days from one recipe; each day is made fresh',
    () async {
      final id = await add();
      await store().setDays(id, 5);
      var p = await live(id);
      expect(p.recipe!.days, 5);
      // Gaps over 15 min keep their clock time: Standup is fixed.
      expect(
        [for (final s in p.recipe!.steps) s.isFixed],
        [false, false, true, false],
      );
      // Monday: tick one, leave the rest.
      await finishTask(p.steps.first.taskId!);

      now = DateTime(2026, 12, 15, 7);
      await store().rollOver(now);
      p = await live(id);
      expect(await day(id), [
        ('Stretch', at(15, 9)),
        ('Revise', at(15, 9, 15)),
        ('Standup', at(15, 11)),
        ('Read', at(15, 11, 15)),
      ]);
      expect(p.done, 0);
      final (first, tally) = p.history.single;
      expect(first, DateTime(2026, 12, 14));
      expect((tally.done, tally.total), (1, 4));
      expect(tally.missed, ['Revise', 'Standup', 'Read']);
      // Monday's open steps left Things: only today's are there.
      final open = await db.select(db.taskTable).get();
      expect(open.length, 5); // Monday's done one + today's four
      // Rolling again the same day does nothing.
      await store().rollOver(now);
      expect((await live(id)).total, 4);

      // Longer later is one field.
      await store().setDays(id, 30);
      expect((await live(id)).recipe!.totalDays, 30);
    },
  );

  test("I'm up moves the flowing steps, not the fixed one; Undo", () async {
    final id = await add();
    await store().setDays(id, 5);
    now = at(14, 9, 40);
    final undo = await store().imUp(now);
    // Everything flowing moves 40 min, keeping its gaps; Standup stays.
    expect(await day(id), [
      ('Stretch', at(14, 9, 40)),
      ('Revise', at(14, 9, 55)),
      ('Standup', at(14, 11)),
      ('Read', at(14, 11, 55)),
    ]);
    await undo!();
    expect((await day(id)).first, ('Stretch', at(14, 9)));
    // An evening plan isn't pulled into the morning.
    now = at(14, 6);
    expect(await store().imUp(now), isNull);
  });

  test('knobs: shift, breaks, stretch, drop nice, not today', () async {
    final id = await add();
    await store().setDays(id, 5);
    final p = await live(id);
    final read = p.steps.last.taskId!;

    var undo = await store().shift(id, 15);
    expect((await day(id)).first.$2, at(14, 9, 15));
    expect((await day(id))[2], ('Standup', at(14, 11))); // fixed stays
    await undo!();

    undo = await store().breaks(id, 10, now);
    expect((await day(id))[1], ('Revise', at(14, 9, 25)));
    expect((await live(id)).recipe!.breakMinutes, 10);
    await undo!();
    expect((await live(id)).recipe!.breakMinutes, 0);

    undo = await store().stretch(id, 15, now);
    expect((await live(id)).steps.first.minutes, 30);
    expect((await day(id))[1], ('Revise', at(14, 9, 30)));
    await undo!();
    expect((await live(id)).steps.first.minutes, 15);

    await store().setNice(id, read, true);
    expect((await live(id)).isNice(read), isTrue);
    undo = await store().dropNice(id, now);
    expect((await day(id)).map((s) => s.$1), isNot(contains('Read')));
    await undo!();
    expect((await day(id)).map((s) => s.$1), contains('Read'));

    undo = await store().notToday(id, now);
    expect((await live(id)).total, 0);
    expect((await live(id)).recipe!.runsOn(now), isFalse);
    await undo!();
    expect((await live(id)).total, 4);
  });

  test('editing today teaches the days after; parts start unticked', () async {
    final id = await add();
    await store().setDays(id, 3);
    final p = await live(id);
    final revise = p.steps[1].taskId!;
    await store().editStep(
      id,
      revise,
      title: 'Revise DSA',
      at: at(14, 9, 15),
      minutes: 45,
      remind: true,
    );
    await store().setMicroSteps(id, revise, const [
      MicroStep('Arrays', done: true),
      MicroStep('Graphs'),
    ]);
    await store().adoptToday(id);
    now = DateTime(2026, 12, 15, 7);
    await store().rollOver(now);
    final next = (await live(id)).steps[1];
    expect((next.title, next.minutes), ('Revise DSA', 45));
    expect(next.micro, const [MicroStep('Arrays'), MicroStep('Graphs')]);
  });

  test('progress: streak, days kept, what slips, the strip', () async {
    final id = await add();
    await store().setDays(id, 10);
    Future<void> finishAll() async {
      for (final s in (await live(id)).steps) {
        await finishTask(s.taskId!);
      }
    }

    Future<void> finish(List<String> titles) async {
      for (final s in (await live(id)).steps) {
        if (titles.contains(s.title)) {
          await finishTask(s.taskId!);
        }
      }
    }

    await finishAll(); // Mon: all
    now = DateTime(2026, 12, 15, 7);
    await store().rollOver(now);
    await finish(['Stretch', 'Revise', 'Standup']); // Tue: Read slips
    now = DateTime(2026, 12, 16, 7);
    await store().rollOver(now);
    await finish(['Stretch', 'Standup']); // Wed: Revise, Read slip
    now = DateTime(2026, 12, 17, 7);
    await store().rollOver(now);
    await store().notToday(id, now); // Thu: off
    now = DateTime(2026, 12, 18, 7);
    await store().rollOver(now);
    await finishAll(); // Fri: all

    final p = planProgress(await live(id), now);
    expect((p.todayDone, p.todayTotal), (4, 4));
    expect(p.streak, 1); // Wed broke it; Thu off doesn't count
    expect((p.keptDays, p.countedDays), (2, 4));
    expect((p.doneSteps, p.allSteps), (13, 16));
    expect(p.slips, ('Read', 2));
    expect(p.dayNumber, 5);
    expect([for (final (_, m) in p.strip) m].take(6), [
      DayMark.done,
      DayMark.partly,
      DayMark.partly,
      DayMark.off,
      DayMark.done,
      DayMark.ahead,
    ]);
  });

  test('a one-day plan keeps working as before', () async {
    final id = await add();
    await store().rollOver(DateTime(2026, 12, 15, 7));
    expect((await live(id)).steps.first.at, at(14, 9));
    final undo = await store().notToday(id, now);
    expect((await day(id)).first.$2, at(15, 9));
    await undo!();
    // Nothing on the database for plans without a recipe.
    await db
        .into(db.taskTable)
        .insert(
          TaskTableCompanion.insert(title: 'Other', plannedDate: Value(now)),
        );
  });
}
