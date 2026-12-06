import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/promises/promise_providers.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/providers/time_tracking_provider.dart';
import 'package:ascent/features/rituals/day_review_screen.dart';
import 'package:ascent/features/rituals/day_ritual.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('which ritual Home offers', () {
    final day = DateTime(2026, 12, 6);
    DateTime at(int h) => DateTime(2026, 12, 6, h);

    test('morning brief before noon, review after six, nothing between', () {
      expect(dayRitualAt(at(7)), DayRitual.morningBrief);
      expect(dayRitualAt(at(14)), isNull);
      expect(dayRitualAt(at(19)), DayRitual.eveningReview);
      expect(dayRitualAt(at(3)), isNull);
    });

    test('once seen today, it stays away until tomorrow', () {
      final today = ritualDay(day);
      expect(dayRitualAt(at(7), briefedDay: today), isNull);
      expect(dayRitualAt(at(19), reviewedDay: today), isNull);
      expect(dayRitualAt(at(19), reviewedDay: '2026-12-05'), isNotNull);
    });
  });

  TodayActivityItem item(
    String title,
    int? taskId, {
    bool done = false,
    String source = 'task',
    bool daily = false,
  }) {
    final now = DateTime.now();
    return TodayActivityItem(
      id: 'task_$taskId$title',
      title: title,
      sourceType: source,
      status: done ? TodayActivityStatus.done : TodayActivityStatus.notStarted,
      elapsedSecondsToday: 0,
      linkedTaskId: taskId,
      categoryTag: 'Task',
      kind: ActivityKind.todo,
      isDailyStanding: daily,
      plannedDate: DateTime(now.year, now.month, now.day, 9),
      scheduledTime: DateTime(now.year, now.month, now.day, 9),
    );
  }

  test('review: doses and daily routines are never carried over', () {
    final r = reviewOf([
      item('Gym', 1, done: true),
      item('Pay rent', 2),
      item('Stretch', 3, daily: true),
      item('Iron', null, source: 'medicine'),
    ]);
    expect(r.done.map((a) => a.title), ['Gym']);
    expect(r.open.map((a) => a.title), ['Pay rent']);
  });

  for (final dark in [false, true]) {
    testWidgets('review: move all to tomorrow with Undo, then close the day '
        '(320 px, 2x, dark=$dark)', (t) async {
      t.view.physicalSize = const Size(320, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day, 9);
      final ids = (await t.runAsync(() async {
        return [
          for (final title in ['Pay rent', 'Call mom'])
            await db.taskDao.insertTask(
              TaskTableCompanion.insert(
                title: title,
                plannedDate: Value(today),
              ),
            ),
        ];
      }))!;
      final items = [
        item('Gym', 99, done: true),
        item('Pay rent', ids[0]),
        item('Call mom', ids[1]),
      ];
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            todayActivitiesProvider.overrideWith((ref) => Stream.value(items)),
            todayWaterMlStreamProvider.overrideWith((ref) => Stream.value(750)),
            activePromisesProvider.overrideWithValue(const AsyncData([])),
          ],
          child: MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const DayReviewScreen(),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      expect(t.takeException(), isNull);
      expect(find.text('You finished 1 thing'), findsOneWidget);
      expect(find.text('750 ml water'), findsOneWidget);

      await t.scrollUntilVisible(
        find.byKey(const ValueKey('day_review_move_all')),
        200,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('day_review_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await t.tap(find.byKey(const ValueKey('day_review_move_all')));
      for (var i = 0; i < 4; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 50));
      }
      final moved = (await t.runAsync(() => db.taskDao.getTaskById(ids[0])))!;
      expect(moved.plannedDate!.day, today.add(const Duration(days: 1)).day);
      expect(find.text('2 things moved to tomorrow'), findsOneWidget);
      // Dismiss the Undo bar so it does not cover Close.
      ScaffoldMessenger.of(
        t.element(find.byKey(const ValueKey('day_review_list'))),
      ).removeCurrentSnackBar();
      await t.pump();

      await t.scrollUntilVisible(
        find.byKey(const ValueKey('day_review_close')),
        200,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('day_review_list')),
          matching: find.byType(Scrollable),
        ),
      );
      await t.tap(find.byKey(const ValueKey('day_review_close')));
      await t.pump();
      expect(prefs.getString(ritualReviewKey), ritualDay(DateTime.now()));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 9));
    });
  }
}
