import 'package:ascent/app/app_navigation.dart';
import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/reminders/reminders_screen.dart';
import 'package:ascent/features/today/things_hub_screen.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A tap anywhere opens the screen the item is on, with it in view and lit
/// for about a second.
void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t, [int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump(const Duration(milliseconds: 40));
    }
  }

  final lit = find.byKey(const ValueKey('spotlight_lit'));

  Future<GoRouter> open(WidgetTester t, String location) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final router = GoRouter(
      initialLocation: '/home',
      routes: [
        GoRoute(path: '/home', builder: (_, _) => const Scaffold()),
        GoRoute(
          path: '/things',
          builder: (_, s) => ThingsHubScreen(
            key: ValueKey('${s.uri.query}:${s.extra}'),
            initialFocusId: s.uri.queryParameters['focus'],
          ),
        ),
        GoRoute(
          path: '/reminders',
          builder: (_, s) => RemindersScreen(
            initialReminderId: int.tryParse(
              s.uri.queryParameters['reminder'] ?? '',
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: AscentTheme.light(),
        ),
      ),
    );
    await t.pump();
    router.open(location);
    await settle(t);
    return router;
  }

  /// Lit, on screen, and the light goes out by itself.
  Future<void> expectLit(WidgetTester t, String title) async {
    for (var i = 0; i < 40 && lit.evaluate().isEmpty; i++) {
      await settle(t, 1);
    }
    final row = find.descendant(of: lit, matching: find.text(title));
    expect(row, findsOneWidget);
    final y = t.getCenter(row).dy;
    expect(y > 60 && y < 740, isTrue, reason: '$title is at $y');
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(lit, findsNothing);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  }

  Future<int> task(String title, DateTime? at) => db.taskDao.insertTask(
    TaskTableCompanion.insert(title: title, plannedDate: Value(at)),
  );

  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  testWidgets('the 100th thing today, from an old link, twice', (t) async {
    late int id;
    await t.runAsync(() async {
      for (var i = 0; i < 100; i++) {
        id = await task('Thing $i', today);
      }
    });
    final title = (await t.runAsync(() => db.taskDao.getTaskById(id)))!.title;
    final router = await open(t, '/today?task=$id');
    await expectLit(t, title);
    router.open('/things?focus=$id');
    await settle(t);
    await expectLit(t, title);
    await close(t);
  });

  testWidgets('a thing on another day opens that day', (t) async {
    final day = today.add(const Duration(days: 12, hours: 20));
    final id = (await t.runAsync(() => task('Call mom', day)))!;
    await open(t, '/things?focus=$id');
    await expectLit(t, 'Call mom');
    await close(t);
  });

  testWidgets('an undated thing is lit in Someday', (t) async {
    final id = (await t.runAsync(() => task('Read that article', null)))!;
    await open(t, '/things?focus=$id');
    await expectLit(t, 'Read that article');
    expect(find.byType(SomedayScreen), findsOneWidget);
    await close(t);
  });

  testWidgets('a deleted thing says so', (t) async {
    await open(t, '/things?focus=999');
    expect(find.textContaining('was deleted'), findsOneWidget);
    await close(t);
  });

  for (final active in [true, false]) {
    testWidgets('a reminder far down its list (active=$active)', (t) async {
      late int id;
      await t.runAsync(() async {
        for (var i = 0; i < 60; i++) {
          final n = active ? i : 60 - i;
          id = await db.reminderDao.insertReminder(
            ReminderTableCompanion.insert(
              title: 'Reminder $i',
              scheduledAt: now.add(Duration(days: 10 + n)),
              isActive: Value(active),
            ),
          );
        }
      });
      await open(t, '/reminders?reminder=$id');
      expect(find.byType(Dialog), findsNothing);
      await expectLit(t, 'Reminder 59');
      await close(t);
    });
  }
}
