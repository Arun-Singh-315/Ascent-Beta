import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/planning/day_planner_provider.dart';
import 'package:ascent/core/planning/planner_models.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/buddy/your_plans_screen.dart';
import 'package:ascent/features/planning/sheets/meal_editor_sheet.dart';
import 'package:ascent/features/planning/sheets/shape_day_sheet.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<AppDatabase> seedDb() async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final day = DateTime(2027, 1, 2);
    await db
        .into(db.taskTable)
        .insert(
          TaskTableCompanion.insert(
            title: 'Project review',
            plannedDate: Value(DateTime(day.year, day.month, day.day, 9, 30)),
            estimatedMinutes: const Value(60),
          ),
        );
    await db
        .into(db.taskTable)
        .insert(
          TaskTableCompanion.insert(
            title: 'Grocery run',
            plannedDate: Value(DateTime(day.year, day.month, day.day, 15, 0)),
            estimatedMinutes: const Value(30),
          ),
        );
    await db
        .into(db.taskTable)
        .insert(
          TaskTableCompanion.insert(
            title: 'Send invoice',
            plannedDate: Value(
              DateTime(day.year, day.month, day.day - 1, 14, 0),
            ),
            estimatedMinutes: const Value(20),
          ),
        );
    return db;
  }

  Widget wrap({
    required AppDatabase db,
    required SharedPreferences prefs,
    required Widget child,
    bool dark = false,
    double scale = 1.0,
    Size size = const Size(390, 844),
  }) => ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPreferencesProvider.overrideWithValue(prefs),
    ],
    child: MaterialApp(
      theme: dark ? AscentTheme.dark() : AscentTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: child,
      ),
    ),
  );

  testWidgets(
    'YourPlansScreen renders Day/Meals/Tracks cleanly at 320 px @ 2.0x (light & dark)',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await seedDb();
      addTearDown(db.close);

      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final dark in [false, true]) {
        await tester.pumpWidget(
          wrap(
            db: db,
            prefs: prefs,
            dark: dark,
            scale: 2.0,
            size: const Size(320, 700),
            child: YourPlansScreen(clock: DateTime(2027, 1, 2, 10, 15)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('your_plans')), findsOneWidget);
        expect(find.byKey(const ValueKey('planner_shape_day')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('planner_dock_input')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // Switch to Meals lens
        await tester.tap(find.text('Meals'));
        await tester.pumpAndSettle();
        expect(find.text('MEAL RHYTHM'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch to Tracks lens
        await tester.tap(find.text('Tracks'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('plans_new')), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }
    },
  );

  testWidgets(
    'ShapeDaySheet & MealEditorSheet open cleanly via showAscentSheet with crisp padding',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = await seedDb();
      addTearDown(db.close);

      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        wrap(
          db: db,
          prefs: prefs,
          scale: 2.0,
          size: const Size(320, 700),
          child: Builder(
            builder: (ctx) => Scaffold(
              body: Column(
                children: [
                  TextButton(
                    key: const ValueKey('open_shape'),
                    onPressed: () => showShapeDaySheet(ctx),
                    child: const Text('Shape'),
                  ),
                  TextButton(
                    key: const ValueKey('open_meal'),
                    onPressed: () => showMealEditorSheet(
                      ctx,
                      dateKey: plannerDateKey(DateTime(2027, 1, 2)),
                      slot: const MealSlotPlan(kind: MealSlotKind.breakfast),
                    ),
                    child: const Text('Meal'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      // Verify ShapeDaySheet opens inside padded AscentCenteredPanel (never flush to edge!)
      await tester.tap(find.byKey(const ValueKey('open_shape')));
      await tester.pumpAndSettle();
      expect(find.text('Shape your day'), findsOneWidget);
      final titleBox = tester.getRect(find.text('Shape your day'));
      // Must be well inset from the 16 px sheet margin (`>= 32 px` from left edge).
      expect(titleBox.left, greaterThanOrEqualTo(30));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('shape_day_apply')));
      await tester.pumpAndSettle();

      // Verify MealEditorSheet also has crisp inset padding.
      await tester.tap(find.byKey(const ValueKey('open_meal')));
      await tester.pumpAndSettle();
      expect(find.text('Plan Breakfast'), findsOneWidget);
      final mealTitleBox = tester.getRect(find.text('Plan Breakfast'));
      expect(mealTitleBox.left, greaterThanOrEqualTo(30));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    },
  );
}
