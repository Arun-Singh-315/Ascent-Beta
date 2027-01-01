import 'package:ascent/core/planning/auto_scheduler.dart';
import 'package:ascent/core/planning/day_balance.dart';
import 'package:ascent/core/planning/day_scheduler.dart';
import 'package:ascent/core/planning/energy_curve.dart';
import 'package:ascent/core/planning/meal_plan_engine.dart';
import 'package:ascent/core/planning/planner_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final day = DateTime(2027, 1, 2);

  test('PlannerPrefs round-trips JSON safely', () {
    const prefs = PlannerPrefs(
      dayStyle: DayStyle.focus,
      energyPeak: EnergyPeak.evening,
      wakeMinute: 8 * 60,
      sleepMinute: 23 * 60,
      bufferMinutes: 15,
      reminderLeadMinutes: 30,
      enabledMeals: {MealSlotKind.breakfast, MealSlotKind.dinner},
    );
    final decoded = PlannerPrefs.decode(prefs.encode());
    expect(decoded.dayStyle, DayStyle.focus);
    expect(decoded.energyPeak, EnergyPeak.evening);
    expect(decoded.wakeMinute, 8 * 60);
    expect(decoded.sleepMinute, 23 * 60);
    expect(decoded.bufferMinutes, 15);
    expect(decoded.reminderLeadMinutes, 30);
    expect(decoded.enabledMeals, {MealSlotKind.breakfast, MealSlotKind.dinner});
  });

  test('Energy curve peaks match selected circadian rhythm', () {
    final morningPeak = energyScoreAt(
      minuteOfDay: 9 * 60 + 30,
      peak: EnergyPeak.morning,
      wakeMinute: 7 * 60,
      sleepMinute: 22 * 60,
    );
    final eveningLow = energyScoreAt(
      minuteOfDay: 9 * 60 + 30,
      peak: EnergyPeak.evening,
      wakeMinute: 7 * 60,
      sleepMinute: 22 * 60,
    );
    expect(morningPeak, greaterThan(eveningLow));
    expect(
      energyFitWarning(
        startMinute: 15 * 60,
        durationMinutes: 60,
        peak: EnergyPeak.morning,
        wakeMinute: 7 * 60,
        sleepMinute: 22 * 60,
      ),
      isNotNull,
    );
  });

  test(
    'DayBalanceSummary builds non-overlapping horizon slices accurately',
    () {
      const prefs = PlannerPrefs(
        dayStyle: DayStyle.balanced,
        wakeMinute: 7 * 60,
        sleepMinute: 22 * 60,
      );
      final blocks = [
        BusyBlock(
          id: 'care:1',
          title: 'Morning dose',
          start: DateTime(2027, 1, 2, 8, 0),
          end: DateTime(2027, 1, 2, 8, 15),
          kind: BusyKind.care,
        ),
        BusyBlock(
          id: 'task:1',
          taskId: 1,
          title: 'Deep work',
          start: DateTime(2027, 1, 2, 9, 30),
          end: DateTime(2027, 1, 2, 11, 0),
          kind: BusyKind.task,
        ),
      ];
      final meals = [
        const MealSlotPlan(
          kind: MealSlotKind.lunch,
          title: 'Dal & roti',
          minuteOfDay: 13 * 60,
          durationMinutes: 40,
        ),
      ];
      final summary = DayBalanceSummary.compute(
        day: day,
        blocks: blocks,
        meals: meals,
        prefs: prefs,
      );
      expect(summary.careMinutes, 15);
      expect(summary.focusMinutes, 90);
      expect(summary.mealMinutes, 40);
      final totalSlices = summary.horizonSlices.fold<int>(
        0,
        (sum, s) => sum + s.minutes,
      );
      expect(totalSlices, prefs.windowMinutes);
      expect(summary.loadState, DayLoadState.light);
    },
  );

  test('suggestBestSlot respects locked care, meals, and buffer minutes', () {
    const prefs = PlannerPrefs(
      wakeMinute: 8 * 60,
      sleepMinute: 20 * 60,
      bufferMinutes: 10,
      energyPeak: EnergyPeak.morning,
    );
    final blocks = [
      BusyBlock(
        id: 'care:1',
        title: 'Morning dose',
        start: DateTime(2027, 1, 2, 9, 0),
        end: DateTime(2027, 1, 2, 9, 30),
        kind: BusyKind.care,
      ),
    ];
    final suggestion = suggestBestSlot(
      durationMinutes: 45,
      busyBlocks: blocks,
      meals: defaultMealSlotsFor(prefs),
      prefs: prefs,
    );
    expect(suggestion, isNotNull);
    // Should not overlap 09:00..09:30 with 10m buffer (08:50..09:40).
    expect(
      suggestion!.startMinute >= 9 * 60 + 40 ||
          suggestion.endMinute <= 8 * 60 + 50,
      isTrue,
    );
  });

  test('computeSmartShift hops cleanly over locked Care doses', () {
    final blocks = [
      BusyBlock(
        id: 'task:1',
        taskId: 1,
        title: 'Review doc',
        start: DateTime(2027, 1, 2, 10, 0),
        end: DateTime(2027, 1, 2, 10, 45),
        kind: BusyKind.task,
      ),
      BusyBlock(
        id: 'care:1',
        title: 'Dose',
        start: DateTime(2027, 1, 2, 11, 0),
        end: DateTime(2027, 1, 2, 11, 15),
        kind: BusyKind.care,
      ),
    ];
    final moved = computeSmartShift(
      blocks: blocks,
      shiftMinutes: 30,
      fromTime: DateTime(2027, 1, 2, 9, 0),
      bufferMinutes: 5,
    );
    expect(moved.containsKey(1), isTrue);
    // Original 10:00+30 = 10:30..11:15 collides with Care 11:00..11:15, so it
    // must hop cleanly past 11:20!
    expect(moved[1]!.isAfter(DateTime(2027, 1, 2, 11, 15)), isTrue);
  });

  test('Meal plan grocery extraction deduplicates & preserves checks', () {
    const meals = [
      MealSlotPlan(
        kind: MealSlotKind.breakfast,
        title: 'Oats bowl',
        ingredients: 'Oats, banana and almonds',
      ),
      MealSlotPlan(
        kind: MealSlotKind.snack,
        title: 'Fruit & nuts',
        ingredients: 'Almonds, apple',
      ),
    ];
    final first = buildGroceryChecklist(meals: meals);
    expect(first.map((e) => e.name).toList(), [
      'Oats',
      'Banana',
      'Almonds',
      'Apple',
    ]);
    final updated = [first[0].copyWith(checked: true), ...first.skip(1)];
    final rebuilt = buildGroceryChecklist(meals: meals, existing: updated);
    expect(rebuilt.first.checked, isTrue);
    expect(guessNourishCategory('Fresh orange juice'), 'juice');
    expect(guessNourishCategory('Green tea'), 'drink');
    expect(guessNourishCategory('Dal & roti'), 'meal');
  });
}
