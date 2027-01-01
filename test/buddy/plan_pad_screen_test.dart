import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/buddy/buddy_plan_writer.dart';
import 'package:ascent/core/buddy/buddy_plans.dart';
import 'package:ascent/core/buddy/plan_book.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/features/buddy/plan_page_screen.dart';
import 'package:ascent/features/buddy/plan_pad_screen.dart';
import 'package:ascent/features/buddy/your_plans_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 6; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(
    WidgetTester t,
    String at, {
    double scale = 1,
    Size size = const Size(400, 900),
    bool dark = false,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final now = DateTime.now();
    final router = GoRouter(
      initialLocation: '/your-plans',
      routes: [
        GoRoute(
          path: '/your-plans',
          builder: (_, _) => const YourPlansScreen(),
          routes: [
            // Noon, so the pad's own start time never matches a typed one.
            GoRoute(
              path: 'new',
              builder: (_, _) => PlanPadScreen(
                clock: DateTime(now.year, now.month, now.day, 12),
              ),
            ),
            GoRoute(
              path: 'edit',
              builder: (_, s) =>
                  PlanPadScreen(planId: s.uri.queryParameters['id']),
            ),
            GoRoute(
              path: 'plan',
              builder: (_, s) =>
                  PlanPageScreen(id: s.uri.queryParameters['id']!),
            ),
          ],
        ),
      ],
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (context, c) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: c!,
          ),
        ),
      ),
    );
    await settle(t);
    if (at != '/your-plans') {
      router.push(at);
      await settle(t);
    }
  }

  Future<void> type(WidgetTester t, String line) async {
    await t.enterText(find.byKey(const ValueKey('pad_next')), line);
    await t.testTextInput.receiveAction(TextInputAction.next);
    await t.pump();
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('write lines like a list, then Add makes the plan', (t) async {
    await pump(t, planPadRoute);
    await type(t, 'gym 45m');
    await type(t, 'call mom at 7pm');
    expect(find.text('Gym'), findsOneWidget);
    expect(find.text('45 min'), findsOneWidget);
    expect(find.text('7:00 pm'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('pad_name')), 'Evening');
    await t.tap(find.byKey(const ValueKey('pad_done')));
    await settle(t);
    final plans = await t.runAsync(() => BuddyPlans(db).all());
    expect(plans!.single.title, 'Evening');
    // Order follows the clock: after 7 pm, Gym (starting now) comes later.
    expect(
      plans.single.steps.map((s) => s.title),
      unorderedEquals(['Gym', 'Call mom']),
    );
    expect(find.byKey(const ValueKey('plan_page')), findsOneWidget);
    await close(t);
  });

  testWidgets('back with something written: keep it as a draft', (t) async {
    await pump(t, planPadRoute);
    await type(t, 'read 20m');
    // The phone's back: never loses what was written.
    await t.binding.handlePopRoute();
    await settle(t);
    await t.tap(find.text('Keep as draft'));
    await settle(t);
    expect(prefs.getString(planDraftKey), contains('Read'));
    await t.tap(find.text('Tracks'));
    await settle(t);
    expect(find.byKey(const ValueKey('plans_draft')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('plans_draft')));
    await settle(t);
    expect(find.text('Read'), findsOneWidget);
    await close(t);
  });

  testWidgets('edit opens the same pad; a swipe removes a line', (t) async {
    late String id;
    await t.runAsync(() async {
      final now = DateTime.now();
      final date = now.add(const Duration(days: 1)).toIso8601String();
      id =
          (await BuddyPlanWriter(db).add({
                'title': 'Tomorrow',
                'items': [
                  {'title': 'Gym', 'date': date, 'time': '18:00'},
                  {'title': 'Read', 'date': date, 'time': '21:00'},
                ],
              }))['plan']
              as String;
    });
    await pump(t, planPadEditRoute(id));
    expect(find.text('Gym'), findsOneWidget);
    await t.drag(find.text('Read'), const Offset(-600, 0));
    await settle(t);
    expect(find.text('Read'), findsNothing);
    await t.tap(find.byKey(const ValueKey('pad_done')));
    await settle(t);
    final page = await t.runAsync(() => BuddyPlans(db).page(id));
    expect(page!.live.steps.map((s) => s.title), ['Gym']);
    await close(t);
  });

  for (final dark in [false, true]) {
    testWidgets('fits at 320 px and text 2.0 (dark=$dark)', (t) async {
      await pump(
        t,
        planPadRoute,
        scale: 2,
        size: const Size(320, 700),
        dark: dark,
      );
      for (var i = 0; i < 12; i++) {
        await type(t, 'step $i 30m');
      }
      expect(t.takeException(), isNull);
      await close(t);
    });
  }
}
