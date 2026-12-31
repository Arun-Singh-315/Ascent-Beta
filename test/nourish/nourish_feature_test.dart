import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/nourish/nourish_providers.dart';
import 'package:ascent/features/nourish/nourish_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NourishDao CRUD & Water link', () {
    late AppDatabase db;
    late NourishDao dao;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      dao = NourishDao(db);
    });

    tearDown(() async {
      await db.close();
    });

    test('habit create, edit, pause/resume, delete + undo', () async {
      final id = await dao.saveHabit(
        title: 'Fresh ABC juice',
        category: 'juice',
        servingNote: '1 glass',
        timeSlot: '08:30',
        fluidMl: 250,
      );
      var rows = await dao.watchHabits().first;
      expect(rows, hasLength(1));
      expect(rows.single.title, 'Fresh ABC juice');
      expect(rows.single.fluidMl, 250);

      await dao.saveHabit(
        id: id,
        title: 'ABC + ginger juice',
        category: 'juice',
        servingNote: 'No sugar',
        timeSlot: '09:00',
        fluidMl: 300,
      );
      rows = await dao.watchHabits().first;
      expect(rows.single.title, 'ABC + ginger juice');
      expect(rows.single.fluidMl, 300);

      await dao.setHabitActive(id, false);
      rows = await dao.watchHabits().first;
      expect(rows.single.isActive, isFalse);

      final restore = await dao.deleteHabitWithUndo(id);
      rows = await dao.watchHabits().first;
      expect(rows, isEmpty);

      await restore();
      rows = await dao.watchHabits().first;
      expect(rows, hasLength(1));
      expect(rows.single.title, 'ABC + ginger juice');
    });

    test('log entry links Water, updates sync, delete + undo cascades', () async {
      final logId = await dao.logEntry(
        title: 'Coconut water',
        category: 'drink',
        fluidMl: 250,
        logToWater: true,
        at: DateTime(2026, 12, 28, 10, 0),
      );
      var waterRows = await db.select(db.waterLogTable).get();
      expect(waterRows, hasLength(1));
      expect(waterRows.single.amountMl, 250);

      // Update fluidMl syncs linked Water entry.
      await dao.updateLog(
        id: logId,
        title: 'Big coconut water',
        category: 'drink',
        status: 'done',
        note: 'Fresh tender coconut',
        fluidMl: 350,
      );
      waterRows = await db.select(db.waterLogTable).get();
      expect(waterRows.single.amountMl, 350);

      // Delete removes BOTH Nourish log and linked Water row; Undo restores both.
      final restore = await dao.deleteLogWithUndo(logId);
      expect(await dao.watchAllLogs().first, isEmpty);
      expect(await db.select(db.waterLogTable).get(), isEmpty);

      await restore();
      final logs = await dao.watchAllLogs().first;
      expect(logs, hasLength(1));
      expect(logs.single.title, 'Big coconut water');
      waterRows = await db.select(db.waterLogTable).get();
      expect(waterRows, hasLength(1));
      expect(waterRows.single.amountMl, 350);
    });

    test('switching a done entry to skipped removes linked Water', () async {
      final logId = await dao.logEntry(
        title: 'Fresh juice',
        category: 'juice',
        fluidMl: 200,
        logToWater: true,
      );
      expect(await db.select(db.waterLogTable).get(), hasLength(1));
      await dao.updateLog(
        id: logId,
        title: 'Fresh juice',
        category: 'juice',
        status: 'skipped',
        fluidMl: 200,
      );
      expect(await db.select(db.waterLogTable).get(), isEmpty);
    });
  });

  group('NourishScreen UI', () {
    Future<void> pumpNourish(
      WidgetTester tester, {
      double scale = 1.0,
      Size size = const Size(390, 844),
      List<NourishHabit> habits = const [],
      List<NourishLog> logs = const [],
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            nourishHabitsProvider.overrideWith((_) => Stream.value(habits)),
            todayNourishLogsProvider.overrideWith((_) => Stream.value(logs)),
            allNourishLogsProvider.overrideWith((_) => Stream.value(logs)),
            todayWaterMlStreamProvider.overrideWith((_) => Stream.value(750)),
            dailyWaterGoalStreamProvider.overrideWith(
              (_) => Stream.value(2500),
            ),
            userProfileStreamProvider.overrideWith((_) => Stream.value(null)),
          ],
          child: MaterialApp(
            theme: AscentTheme.light(),
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: const NourishScreen(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('tabs switch cleanly and render hero, habits, and insights', (
      tester,
    ) async {
      final now = DateTime.now();
      await pumpNourish(
        tester,
        habits: [
          NourishHabit(
            id: 1,
            uuid: 'u1',
            title: 'Fresh ABC juice',
            category: 'juice',
            servingNote: '1 glass',
            timeSlot: '09:00',
            fluidMl: 250,
            daysOfWeek: '1,2,3,4,5,6,7',
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        ],
        logs: [
          NourishLog(
            id: 1,
            uuid: 'l1',
            habitId: null,
            title: 'Seasonal fruit',
            category: 'fruit',
            dateStr: '2026-12-28',
            status: 'done',
            note: '1 bowl',
            loggedAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );
      expect(find.text('ASCENT NOURISH'), findsOneWidget);
      expect(find.textContaining('Water · 0.8 / 2.5 L'), findsOneWidget);
      expect(find.text('Fresh ABC juice'), findsOneWidget);
      expect(find.text('Seasonal fruit'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('nourish_tab_habits')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('STARTER IDEAS (1 TAP TO ADD)'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('nourish_tab_insights')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('Category balance'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('zero overflow at 320 px and text scale 2.0', (tester) async {
      final now = DateTime.now();
      await pumpNourish(
        tester,
        scale: 2.0,
        size: const Size(320, 800),
        habits: [
          NourishHabit(
            id: 1,
            uuid: 'u1',
            title: 'Fresh seasonal fruit bowl',
            category: 'fruit',
            servingNote: '1 bowl before lunch',
            timeSlot: '11:00',
            daysOfWeek: '1,2,3,4,5,6,7',
            isActive: true,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('nourish_tab_habits')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('nourish_tab_insights')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  });
}
