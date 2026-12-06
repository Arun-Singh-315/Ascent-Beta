import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/home/widgets/activity_actions.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/shared/widgets/ascent_action_menu.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  testWidgets('grouped menus show one heading per group', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AscentTheme.light(),
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showAscentActionMenu<String>(
                  context: c,
                  title: 'Call mom',
                  actions: const [
                    AscentAction('a', 'Today', AppIcons.today, group: 'When'),
                    AscentAction(
                      'b',
                      'Tomorrow',
                      AppIcons.today,
                      group: 'When',
                    ),
                    AscentAction('c', 'Edit', AppIcons.edit, group: 'Change'),
                  ],
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('When'), findsOneWidget);
    expect(find.text('Change'), findsOneWidget);
  });

  Future<(int, TodayActivityItem)> seed(WidgetTester t) async {
    final id = (await t.runAsync(
      () => db.taskDao.insertTask(
        TaskTableCompanion.insert(
          title: 'Call mom',
          plannedDate: Value(DateTime.now()),
        ),
      ),
    ))!;
    return (
      id,
      TodayActivityItem(
        id: 'task_$id',
        title: 'Call mom',
        kind: ActivityKind.todo,
        status: TodayActivityStatus.notStarted,
        sourceType: 'task',
        categoryTag: 'Task',
        elapsedSecondsToday: 0,
        linkedTaskId: id,
        plannedDate: DateTime.now(),
      ),
    );
  }

  Future<void> openMenu(WidgetTester t, TodayActivityItem a) async {
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AscentTheme.light(),
          home: Consumer(
            builder: (c, ref, _) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showActivityActions(c, ref, a),
                  child: const Text('go'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
  }

  Future<void> pick(WidgetTester t, String label) async {
    await t.ensureVisible(find.text(label));
    await t.pumpAndSettle();
    await t.tap(find.text(label));
    for (var i = 0; i < 5; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('Things: Anytime clears the date', (t) async {
    final (id, a) = await seed(t);
    await openMenu(t, a);
    // Everyday actions sit in the quick row; the rest in short groups.
    expect(find.byKey(const ValueKey('action_quick_tomorrow')), findsOneWidget);
    expect(find.text('Move to'), findsOneWidget);
    expect(find.text('Turn into'), findsOneWidget);
    await pick(t, 'Anytime (no date)');
    final task = await t.runAsync(() => db.taskDao.getTaskById(id));
    expect(task!.plannedDate, isNull);
  });

  testWidgets('Things: Duplicate makes a copy', (t) async {
    final (_, a) = await seed(t);
    await openMenu(t, a);
    await pick(t, 'Duplicate');
    final all = await t.runAsync(() => db.select(db.taskTable).get());
    expect(all!.where((x) => x.title == 'Call mom').length, 2);
  });

  testWidgets('Things: Turn into a thought saves it to Mind', (t) async {
    final (_, a) = await seed(t);
    await openMenu(t, a);
    await pick(t, 'Thought');
    final thoughts = await t.runAsync(() => db.select(db.thoughtTable).get());
    expect(thoughts!.single.content, 'Call mom');
  });
}
