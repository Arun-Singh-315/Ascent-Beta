import 'package:ascent/core/buddy/plan_recipe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final mon = DateTime(2026, 12, 14); // a Monday
  DateTime at(int d, int h, [int m = 0]) => DateTime(2026, 12, d, h, m);

  final prep = PlanRecipe(
    from: mon,
    days: 30,
    weekdays: {1, 2, 3, 4, 5},
    start: '18:00',
    steps: const [
      RecipeStep('Gym', minutes: 45),
      RecipeStep('Call mom', fixed: '19:00', minutes: 15),
      RecipeStep('DSA', minutes: 60),
      RecipeStep('Read', minutes: 30, nice: true),
    ],
  );

  test('which days it runs, and the day count', () {
    expect(prep.runsOn(mon), isTrue);
    expect(prep.runsOn(DateTime(2026, 12, 19)), isFalse); // Saturday
    expect(prep.runsOn(DateTime(2026, 12, 13)), isFalse); // before
    expect(prep.runsOn(DateTime(2027, 1, 13)), isFalse); // after 30 days
    expect(prep.dayNumber(DateTime(2026, 12, 21)), 6);
    expect(prep.totalDays, 22);
    final off = prep.skipping(mon);
    expect(off.runsOn(mon), isFalse);
    expect(off.nextDay(mon), DateTime(2026, 12, 15));
    expect(off.skipping(mon, on: false), prep);
  });

  test('a day is laid out around the fixed step, with breaks', () {
    final day = layDay(prep, mon);
    expect(
      [for (final s in day) (s.index, s.at)],
      [
        (0, at(14, 18)),
        (1, at(14, 19)), // Call mom, fixed
        (2, at(14, 19, 15)), // DSA waits for the call
        (3, at(14, 20, 15)),
      ],
    );
    final paused = layDay(prep.copyWith(breakMinutes: 10), mon);
    // A break after the call too.
    expect(paused[2].at, at(14, 19, 25));
    expect(paused[3].at, at(14, 20, 35));
    expect(layDay(prep, DateTime(2026, 12, 19)), isEmpty);
  });

  test('it moves with you: a later start slides only the flowing steps', () {
    final day = layDay(prep, mon, anchor: at(14, 18, 40));
    expect(day.firstWhere((s) => s.index == 1).at, at(14, 19)); // fixed
    expect(day.firstWhere((s) => s.index == 0).at, at(14, 19, 15));
    expect(day.firstWhere((s) => s.index == 2).at, at(14, 20));
  });

  test('reflow and shift move only open, flowing steps', () {
    final today = <TodayStep>[
      (id: 1, at: at(14, 18), minutes: 45, fixed: false, done: true),
      (id: 2, at: at(14, 19), minutes: 15, fixed: true, done: false),
      (id: 3, at: at(14, 19, 15), minutes: 60, fixed: false, done: false),
      (id: 4, at: at(14, 20, 15), minutes: 30, fixed: false, done: false),
    ];
    // Starting at 6:50, DSA still can't begin before the call ends.
    expect(reflow(today, at(14, 18, 50)), isEmpty);
    expect(reflow(today, at(14, 19, 30)), {
      3: at(14, 19, 30),
      4: at(14, 20, 30),
    });
    expect(shiftOpen(today, 15), {3: at(14, 19, 30), 4: at(14, 20, 30)});
  });

  test('saved and read back the same', () {
    final back = PlanRecipe.fromJson(
      prep.copyWith(breakMinutes: 5).skipping(mon).toJson(),
    );
    expect(back, prep.copyWith(breakMinutes: 5).skipping(mon));
    expect(PlanRecipe.fromJson(null), isNull);
    expect(PlanRecipe.fromJson({'from': 'x'}), isNull);
  });

  test('a long plan is still quick to read', () {
    final year = prep.copyWith(days: 365, weekdays: const {});
    expect(year.totalDays, 365);
    expect(layDay(year, DateTime(2027, 6, 1)).length, 4);
  });
}
