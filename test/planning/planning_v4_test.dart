import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/planning/auto_scheduler.dart';
import 'package:ascent/core/planning/day_balance.dart';
import 'package:ascent/core/planning/day_planner_provider.dart';
import 'package:ascent/core/planning/day_scheduler.dart';
import 'package:ascent/core/planning/planner_models.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/planning/sheets/weekly_grid_sheet.dart';
import 'package:ascent/features/planning/widgets/evening_shutdown_strip.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'computeAutoBalancePlan packs tasks around Care locks without overlap',
    () {
      final day = DateTime(2027, 1, 2);
      final prefs = PlannerPrefs(
        wakeMinute: 7 * 60,
        sleepMinute: 22 * 60,
        energyPeak: EnergyPeak.morning,
        bufferMinutes: 10,
        enabledMeals: const {MealSlotKind.lunch},
      );
      final lockedCare = BusyBlock(
        id: 'care_1',
        title: 'Care dose',
        start: DateTime(2027, 1, 2, 9, 0),
        end: DateTime(2027, 1, 2, 9, 30),
        kind: BusyKind.care,
      );
      final meals = [
        const MealSlotPlan(
          kind: MealSlotKind.lunch,
          minuteOfDay: 13 * 60,
          durationMinutes: 45,
          enabled: true,
        ),
      ];

      final plan = computeAutoBalancePlan(
        day: day,
        existingBlocks: [lockedCare],
        pendingTasks: const [
          (id: 1, title: 'Deep architecture', minutes: 90),
          (id: 2, title: 'Quick email sweep', minutes: 20),
        ],
        meals: meals,
        prefs: prefs,
        earliestMinute: 7 * 60,
      );

      expect(plan.containsKey(1), isTrue);
      expect(plan.containsKey(2), isTrue);
      final s1 = plan[1]!;
      final e1 = s1.add(const Duration(minutes: 90));
      final s2 = plan[2]!;
      final e2 = s2.add(const Duration(minutes: 20));
      // Must not overlap locked Care dose (9:00–9:30)
      expect(
        !(s1.isBefore(lockedCare.end) && e1.isAfter(lockedCare.start)),
        isTrue,
      );
      expect(
        !(s2.isBefore(lockedCare.end) && e2.isAfter(lockedCare.start)),
        isTrue,
      );
      // Must not overlap each other
      expect(!(s1.isBefore(e2) && e1.isAfter(s2)), isTrue);
    },
  );

  testWidgets('EveningShutdownStrip & WeeklyGridSheet fit 320px @ 2.0x', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final day = DateTime(2027, 1, 2);
    final bars = [
      for (var i = 0; i < 7; i++)
        WeekDayLoadBar(
          day: day.add(Duration(days: i)),
          bookedMinutes: i * 60,
          targetMinutes: 300,
          loadState: i >= 5
              ? DayLoadState.overloaded
              : i >= 3
              ? DayLoadState.busy
              : DayLoadState.balanced,
        ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AscentTheme.dark(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 720),
              textScaler: TextScaler.linear(2.0),
            ),
            child: Scaffold(
              body: Builder(
                builder: (ctx) => SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      EveningShutdownStrip(
                        completedToday: 4,
                        openCount: 2,
                        onMoveToTomorrow: () {},
                        onDismiss: () {},
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        key: const ValueKey('open_week'),
                        onPressed: () => showWeeklyGridSheet(
                          ctx,
                          bars: bars,
                          selectedDay: day,
                          onSelectDay: (_) {},
                        ),
                        child: const Text('Open week'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('4 wins logged today · 2 still open.'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('open_week')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Weekly rhythm'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('weekly_copy_tomorrow_btn')),
      findsOneWidget,
    );

    await tester.runAsync(() => db.close());
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });
}
