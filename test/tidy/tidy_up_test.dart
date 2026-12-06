import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/tidy/tidy_up.dart';
import 'package:ascent/features/tidy/tidy_up_screen.dart';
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
  late AppDatabase db;
  late TidyService tidy;
  final now = DateTime(2026, 12, 6, 10);

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase.forTesting(NativeDatabase.memory());
    tidy = TidyService(db, clock: () => now);
  });
  tearDown(() => db.close());

  Future<int> todo(String title, DateTime? day, {bool done = false}) =>
      db.taskDao.insertTask(
        TaskTableCompanion.insert(
          title: title,
          plannedDate: Value(day),
          actualCompletedDate: Value(done ? day : null),
        ),
      );

  Future<int> medicine(String name, {String type = 'tablet'}) =>
      db.medicineDao.insertMedicine(
        MedicineTableCompanion.insert(
          name: name,
          dosage: '1',
          scheduledTimes: '["08:00"]',
          durationDays: const Value(7),
          startDate: now,
          type: Value(type),
        ),
      );

  Future<void> visit(String id, String name) => db
      .into(db.visitTable)
      .insert(
        VisitTableCompanion.insert(
          id: id,
          name: name,
          at: now,
          createdAt: now,
          updatedAt: now,
        ),
      );

  group('look-alike names', () {
    test('typos and accents match; different words do not', () {
      expect(tidyLookAlike('Homeopathy', 'Homoeopathy'), isTrue);
      expect(tidyLookAlike('Café Mocha', 'cafe mocha!'), isTrue);
      expect(tidyLookAlike('Iron', 'Iran'), isFalse, reason: 'too short');
      expect(tidyLookAlike('Vitamin D', 'Vitamin B12'), isFalse);
    });

    test('look-alikes form one group; other forms stay out', () async {
      await medicine('Homeopathy');
      await medicine('Homoeopathy');
      await medicine('Homeopathy');
      await medicine('Homeopathy', type: 'drops');
      final groups = lookAlikeMedicines(
        await db.select(db.medicineTable).get(),
      );
      expect(groups, hasLength(1));
      expect(groups.single, hasLength(3));
      expect(groups.single.map((m) => m.type).toSet(), {'tablet'});
      final s = (await tidy.suggestions()).where(
        (s) => s.kind == TidyKind.lookAlikeMedicines,
      );
      expect(s.single.title, '3 medicines look alike');
    });
  });

  test('late to-dos: only open, dated, over a week late', () async {
    await todo('Old one', DateTime(2026, 11, 20));
    await todo('Done old', DateTime(2026, 11, 20), done: true);
    await todo('Last week', DateTime(2026, 12, 2));
    await todo('Someday', null);
    final late = lateTodos(await db.select(db.taskTable).get(), now);
    expect(late.map((t) => t.title), ['Old one']);
  });

  test('nothing to tidy gives no suggestions', () async {
    await todo('Today', now);
    expect(await tidy.suggestions(), isEmpty);
  });

  test('Move to Someday clears the dates, and Undo restores them', () async {
    final a = await todo('A', DateTime(2026, 11, 1));
    final b = await todo('B', DateTime(2026, 11, 2, 9));
    final s = (await tidy.suggestions()).single;
    expect(s.kind, TidyKind.lateTodos);
    expect(s.title, '2 to-dos are over a week late');

    final undo = await tidy.apply(s);
    expect((await db.taskDao.getTaskById(a))!.plannedDate, isNull);
    expect(await tidy.suggestions(), isEmpty);

    await undo();
    expect(
      (await db.taskDao.getTaskById(b))!.plannedDate,
      DateTime(2026, 11, 2, 9),
    );
  });

  test(
    'old reminders clear with their thought links; Undo brings them back',
    () async {
      final old = await db.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: 'Pay rent',
          scheduledAt: DateTime(2026, 9, 1),
          isActive: const Value(false),
        ),
      );
      await db.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: 'Recent',
          scheduledAt: DateTime(2026, 12, 1),
          isActive: const Value(false),
        ),
      );
      await db.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: 'Still on',
          scheduledAt: DateTime(2026, 9, 1),
        ),
      );
      final thought = await db.thoughtDao.insertThought(
        ThoughtTableCompanion.insert(content: 'Rent idea'),
      );
      await db
          .into(db.thoughtReminderLinkTable)
          .insert(
            ThoughtReminderLinkTableCompanion.insert(
              thoughtId: thought,
              reminderId: old,
            ),
          );

      final s = (await tidy.suggestions()).single;
      expect(s.ids, [old]);
      final undo = await tidy.apply(s);
      expect(await db.reminderDao.getReminderById(old), isNull);
      expect(await db.select(db.reminderTable).get(), hasLength(2));

      await undo();
      expect((await db.reminderDao.getReminderById(old))!.title, 'Pay rent');
      expect(await db.reminderDao.getLinkedThoughtIds(old), [thought]);
    },
  );

  test('a place typed two ways takes the more-used name, with Undo', () async {
    await visit('v1', 'Baga Beach');
    await visit('v2', 'Baga Beach');
    await visit('v3', 'Bagaa Beach');
    final s = (await tidy.suggestions()).single;
    expect(s.names, ['Baga Beach', 'Bagaa Beach']);
    final undo = await tidy.apply(s);
    final names = (await db.select(db.visitTable).get()).map((v) => v.name);
    expect(names.toSet(), {'Baga Beach'});
    await undo();
    final back = await (db.select(
      db.visitTable,
    )..where((v) => v.id.equals('v3'))).getSingle();
    expect(back.name, 'Bagaa Beach');
  });

  test('Not now hides a suggestion for a while', () async {
    await todo('Old', DateTime(2026, 11, 1));
    await tidy.notNow((await tidy.suggestions()).single);
    expect(await tidy.suggestions(), isEmpty);
  });

  for (final dark in [false, true]) {
    testWidgets('screen: apply with Undo, fits 320 px at 2x (dark=$dark)', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final id = (await t.runAsync(() => todo('Old', DateTime(2026, 11, 1))))!;
      await t.runAsync(() => medicine('Homeopathy'));
      await t.runAsync(() => medicine('Homoeopathy'));
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPreferencesProvider.overrideWithValue(prefs),
            tidyServiceProvider.overrideWithValue(tidy),
          ],
          child: MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const TidyUpScreen(),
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
      expect(find.text('1 to-do is over a week late'), findsOneWidget);
      expect(find.text('“Homeopathy” and “Homoeopathy”'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('tidy_apply_late_todos')));
      await flush();
      expect(find.text('1 to-do is over a week late'), findsNothing);
      expect(find.text('Moved to Someday'), findsOneWidget);
      expect(
        (await t.runAsync(() => db.taskDao.getTaskById(id)))!.plannedDate,
        isNull,
      );

      await t.tap(find.text('Undo'));
      await flush();
      expect(find.text('1 to-do is over a week late'), findsOneWidget);
      expect(t.takeException(), isNull);

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 9));
    });
  }
}
