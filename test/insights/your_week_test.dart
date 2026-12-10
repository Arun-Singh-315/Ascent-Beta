import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/insights/weekly_insights.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/insights/your_week_screen.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late WeekService service;
  // Wednesday 9 Dec 2026, evening.
  final now = DateTime(2026, 12, 9, 20);

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = WeekService(db, clock: () => now);
  });
  tearDown(() => db.close());

  String money(int minor) => '₹${minor ~/ 100}';

  test('this week is cut at today, and so is the week before', () {
    final w = WeekWindow.of(now);
    expect(w.from, DateTime(2026, 12, 7));
    expect(w.to, DateTime(2026, 12, 10));
    expect(w.prevFrom, DateTime(2026, 11, 30));
    expect(w.prevTo, DateTime(2026, 12, 3));
    final last = WeekWindow.of(now, offset: 1);
    expect(last.from, DateTime(2026, 11, 30));
    expect(last.to, DateTime(2026, 12, 7));
    expect(last.prevTo, last.from);
  });

  test('areas with no data in either week are left out', () {
    expect(
      weekLines(const WeekNumbers(), const WeekNumbers(), money: money),
      isEmpty,
    );
    final lines = weekLines(
      const WeekNumbers(done: 3, waterByDay: [1500, 2400, 0]),
      const WeekNumbers(done: 1),
      money: money,
    );
    expect(lines.map((l) => l.area), [WeekArea.things, WeekArea.water]);
    expect(lines[0].value, '3 done');
    expect(lines[0].before, 'Last week: 1');
    expect(lines[1].value, '1.3 L a day');
    expect(lines[1].detail, 'Best day: Tue, 2.4 L');
    expect(lines[1].before, isNull);
  });

  test('numbers come from the database; skipped doses do not count', () async {
    await db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: 'Done this week',
        actualCompletedDate: Value(DateTime(2026, 12, 8, 9)),
      ),
    );
    await db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: 'Done last week',
        actualCompletedDate: Value(DateTime(2026, 12, 1, 9)),
      ),
    );
    final med = await db.medicineDao.insertMedicine(
      MedicineTableCompanion.insert(
        name: 'Iron',
        dosage: '1',
        scheduledTimes: '["08:00"]',
        durationDays: const Value(7),
        startDate: DateTime(2026, 12, 7),
      ),
    );
    Future<void> dose(String day, {bool taken = false, String? skip}) => db
        .into(db.medicineLogTable)
        .insert(
          MedicineLogTableCompanion.insert(
            medicineId: med,
            dateStr: day,
            timeSlot: '08:00',
            isTaken: Value(taken),
            skipReason: Value(skip),
          ),
        );
    // An older dose with its hidden to-do: counted as medicine only.
    final hidden = await db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: 'Iron',
        actualCompletedDate: Value(DateTime(2026, 12, 7, 8)),
      ),
    );
    await db
        .into(db.medicineLogTable)
        .insert(
          MedicineLogTableCompanion.insert(
            medicineId: med,
            dateStr: '2026-12-07',
            timeSlot: '08:00',
            isTaken: const Value(true),
            linkedTaskId: Value(hidden),
          ),
        );
    await dose('2026-12-08', skip: 'Fasting');
    await dose('2026-12-09');
    await dose('2026-12-10'); // not due yet
    await db
        .into(db.waterLogTable)
        .insert(
          WaterLogTableCompanion.insert(
            amountMl: 500,
            timestamp: Value(DateTime(2026, 12, 8, 11)),
            date: DateTime(2026, 12, 8),
          ),
        );
    await db
        .into(db.financeTransactionTable)
        .insert(
          FinanceTransactionTableCompanion.insert(
            title: 'Lunch',
            amount: 250,
            date: DateTime(2026, 12, 9, 13),
          ),
        );

    final (week, before) = await service.load(WeekWindow.of(now));
    expect(week.done, 1);
    expect(before.done, 1);
    expect((week.dosesTaken, week.dosesDue), (1, 2));
    expect(week.waterByDay, [0, 500, 0]);
    expect(week.spentMinor, 25000);
    expect(week.spendCount, 1);
  });

  for (final dark in [false, true]) {
    testWidgets('screen fits 320 px at 2x and pages back (dark=$dark)', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.runAsync(
        () => db.taskDao.insertTask(
          TaskTableCompanion.insert(
            title: 'Done',
            actualCompletedDate: Value(DateTime(2026, 12, 8, 9)),
          ),
        ),
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            weekServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const YourWeekScreen(),
          ),
        ),
      );
      Future<void> flush() async {
        for (var i = 0; i < 5; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump(const Duration(milliseconds: 50));
        }
      }

      await flush();
      expect(t.takeException(), isNull);
      expect(find.text('This week so far'), findsOneWidget);
      expect(find.byKey(const ValueKey('your_week_things')), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('your_week_previous')));
      await flush();
      expect(find.text('Last week'), findsOneWidget);
      expect(find.byKey(const ValueKey('your_week_empty')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
