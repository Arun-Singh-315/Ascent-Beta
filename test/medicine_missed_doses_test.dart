import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/medicine/medicine_service.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/medicine/missed_doses.dart';
import 'package:ascent/features/today/models/things_day.dart';
import 'package:ascent/features/today/models/things_sections.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late MedicineService service;
  final now = DateTime.now();
  final today = DateFormat('yyyy-MM-dd').format(now);

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = MedicineService(db, syncAlerts: false);
  });
  tearDown(() => db.close());

  /// Two medicines, twice a day, started three days ago: six missed doses
  /// before today.
  Future<void> seed() async {
    for (final name in ['Iron', 'Omega 3']) {
      await service.addMedicine(
        name: name,
        dosage: '1 tablet',
        scheduledTimes: const ['08:00', '16:00'],
        durationDays: 5,
        startDate: DateTime(now.year, now.month, now.day - 3),
      );
    }
  }

  test('old dose to-dos are recognised and read as medicine', () async {
    // Doses used to be mirrored as to-dos; old rows still exist on devices.
    final id = await db.taskDao.insertTask(
      TaskTableCompanion.insert(
        title: 'Iron (medicine) (1 tablet) — 4:00 PM',
        notes: Value(
          'After food • Medicine schedule for ${DateFormat('EEE, MMM d').format(now)}',
        ),
        plannedDate: Value(DateTime(now.year, now.month, now.day)),
        priority: const Value('high'),
      ),
    );
    final dose = (await db.taskDao.getTaskById(id))!;
    expect(MedicineService.isDoseTask(dose.title, dose.notes), isTrue);
    expect(
      MedicineService.isDoseTask('Buy medicine (medicine) (x)', ''),
      isFalse,
    );
    final item = upcomingItemFromTask(dose);
    expect(item.sourceType, 'medicine');
    expect(item.title, 'Iron');
    expect(item.scheduledTime?.hour, 16);
    expect(item.priority, isNull);
  });

  test('doses are not counted as things', () {
    TodayActivityItem item(String id, String source, bool done) =>
        TodayActivityItem(
          id: id,
          title: id,
          sourceType: source,
          status: done
              ? TodayActivityStatus.done
              : TodayActivityStatus.notStarted,
          elapsedSecondsToday: 0,
          linkedTaskId: id.hashCode,
          categoryTag: 'Task',
          kind: ActivityKind.todo,
          plannedDate: DateTime(now.year, now.month, now.day, 9),
          scheduledTime: DateTime(now.year, now.month, now.day, 9),
        );
    final day = buildThingsDay(
      day: now,
      now: now,
      items: [
        item('a', 'task', true),
        item('b', 'task', false),
        item('m1', 'medicine', true),
        item('m2', 'medicine', false),
      ],
      reminders: const [],
    );
    expect((day.left, day.done), (1, 1));
  });

  test(
    'missed doses: only earlier days, not taken, active medicines',
    () async {
      await seed();
      final from = DateFormat(
        'yyyy-MM-dd',
      ).format(DateTime(now.year, now.month, now.day - 14));
      var missed = await db.medicineDao.watchMissedLogs(from, today).first;
      expect(missed, hasLength(12)); // 2 medicines × 2 times × 3 days
      expect(groupMissed(missed), hasLength(6)); // one line per day and time
      // Taking a whole time at once: one call.
      await service.setDoses([missed[0].id, missed[1].id], true);
      missed = await db.medicineDao.watchMissedLogs(from, today).first;
      expect(missed, hasLength(10));
    },
  );

  testWidgets('one "Earlier doses" line; Start fresh hides it with Undo', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.runAsync(seed);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          medicineServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          theme: AscentTheme.dark(),
          home: const Scaffold(body: MissedDosesRow()),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(find.byKey(const ValueKey('missed_doses_row')), findsOneWidget);
    expect(find.textContaining('12 doses not marked since'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('missed_doses_row')));
    await t.pumpAndSettle();
    expect(find.text('Took it'), findsNWidgets(6));
    await t.tap(find.byKey(const ValueKey('missed_doses_clear')));
    for (var i = 0; i < 5; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('missed_doses_row')), findsNothing);
    // Nothing deleted: the doses are still on record as not taken.
    final logs = await t.runAsync(() => db.select(db.medicineLogTable).get());
    expect(
      logs!.where((l) => !l.isTaken && l.dateStr.compareTo(today) < 0),
      hasLength(12),
    );
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 15)); // the Undo bar's timer
  });
}
