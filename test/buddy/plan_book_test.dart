import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/buddy/buddy_plan_writer.dart';
import 'package:ascent/core/buddy/buddy_plans.dart';
import 'package:ascent/core/buddy/plan_alerts.dart';
import 'package:ascent/core/buddy/plan_book.dart';
import 'package:ascent/core/buddy/plan_days.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ascent/features/buddy/plan_page_screen.dart';
import 'package:ascent/features/buddy/your_plans_screen.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Map<String, dynamic> _plan({String date = '2026-12-09', String? title}) => {
  'title': title ?? 'Your evening',
  'items': [
    {
      'kind': 'todo',
      'title': 'Gym',
      'date': date,
      'time': '18:00',
      'minutes': 45,
    },
    {'kind': 'todo', 'title': 'Call mom', 'date': date, 'time': '20:00'},
    {'kind': 'reminder', 'title': 'Lights out', 'date': date, 'time': '22:00'},
  ],
};

Future<void> _finish(AppDatabase db, int id) =>
    (db.update(db.taskTable)..where((t) => t.id.equals(id))).write(
      TaskTableCompanion(actualCompletedDate: Value(DateTime(2026, 12, 9, 19))),
    );

void main() {
  late AppDatabase db;
  late BuddyPlans store;
  final now = DateTime(2026, 12, 9, 17);
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = BuddyPlans(db, clock: () => now);
  });
  tearDown(() => db.close());

  Future<String> add([Map<String, dynamic>? plan]) async =>
      (await BuddyPlanWriter(db, clock: () => now).add(plan ?? _plan()))['plan']
          as String;

  group('after it is added', () {
    test('a finished plan is still there, whole', () async {
      final id = await add();
      for (final s in (await store.page(id))!.live.steps) {
        await _finish(db, s.taskId!);
      }
      final p = (await store.page(id))!;
      expect(p.live.finished, isTrue);
      expect(p.live.steps.map((s) => s.title), ['Gym', 'Call mom']);
      expect(p.reminders.single.title, 'Lights out');
      final later = DateTime(2027, 3, 1);
      expect(planShelf((await store.all()).single, later), PlanShelf.past);
    });

    test('"Tomorrow" is named after its day, wherever it goes', () async {
      final id = await add(_plan(date: '2026-12-10', title: 'Tomorrow'));
      Future<String> name(String id) async => (await store.page(id))!.title;
      expect(await name(id), 'Thursday');
      // Saving the name it shows is no change.
      expect(await store.rename(id, 'Thursday'), isNull);
      await store.moveTo(id, DateTime(2026, 12, 12));
      expect(await name(id), 'Saturday');
      final (again, _) = (await store.again(id, DateTime(2026, 12, 14)))!;
      expect(await name(again), 'Monday');
      await store.rename(id, 'Deep work');
      expect(await name(id), 'Deep work');

      final day = DateTime(2026, 12, 10);
      expect(planName('Tomorrow morning', day), 'Thursday morning');
      expect(planName('Plan for tonight', day), 'Plan for Thursday night');
      expect(planName('Your evening', day), 'Your evening');
    });

    test(
      'micro steps live in the step, can fit its length, and undo',
      () async {
        final id = await add();
        final gym = (await store.page(id))!.live.steps.first;
        final undo = await store.setMicroSteps(
          id,
          gym.taskId!,
          breakDown('Gym', minutes: 60),
          fit: true,
        );
        var step = (await store.page(id))!.live.steps.first;
        expect(step.micro.first.text, 'Warm-up');
        expect(step.minutes, 60);
        // Ticking one is not finishing the step.
        await store.setMicroSteps(id, gym.taskId!, [
          step.micro.first.copyWith(done: true),
          ...step.micro.skip(1),
        ]);
        step = (await store.page(id))!.live.steps.first;
        expect((step.micro.first.done, step.done), (true, false));
        await undo!();
        step = (await store.page(id))!.live.steps.first;
        expect(step.micro, isEmpty);
        expect(step.minutes, 45);
      },
    );

    test('a step changes everywhere, and Undo puts it back', () async {
      final id = await add();
      final gym = (await store.page(id))!.live.steps.first;
      final undo = await store.editStep(
        id,
        gym.taskId!,
        title: 'Swim',
        at: DateTime(2026, 12, 9, 17, 30),
        minutes: 60,
        remind: false,
      );
      var p = (await store.page(id))!;
      expect(p.live.steps.first.title, 'Swim');
      expect(p.live.row.startsAt, DateTime(2026, 12, 9, 17, 30));
      final task = await db.taskDao.getTaskById(gym.taskId!);
      expect((task!.title, task.estimatedMinutes), ('Swim', 60));
      // Quieted: only the other step is nudged.
      expect(planAlerts([p.live], now).map((a) => a.copy.title), [
        'Call mom in 10 min',
      ]);
      await undo!();
      p = (await store.page(id))!;
      expect(p.live.steps.first.title, 'Gym');
      expect(p.live.steps.first.at, DateTime(2026, 12, 9, 18));
      expect(planAlerts([p.live], now), hasLength(2));
    });

    test('nudges follow the plan: earlier, at the start, or off', () async {
      final id = await add();
      Future<List<DateTime>> at(int? lead) async {
        await store.setLead(id, lead);
        return [
          for (final a in planAlerts([(await store.page(id))!.live], now)) a.at,
        ];
      }

      expect(await at(30), [
        DateTime(2026, 12, 9, 17, 30),
        DateTime(2026, 12, 9, 19, 30),
      ]);
      expect((await at(0)).first, DateTime(2026, 12, 9, 18));
      expect(await at(null), isEmpty);
    });

    test('steps can be added and removed, with Undo', () async {
      final id = await add();
      final undoAdd = await store.addStep(
        id,
        title: 'Read',
        at: DateTime(2026, 12, 9, 21),
        minutes: 30,
      );
      var p = (await store.page(id))!;
      expect(p.live.steps.last.title, 'Read');
      final undoRemove = await store.removeStep(id, p.live.steps.first.taskId!);
      expect((await store.page(id))!.live.total, 2);
      await undoRemove!();
      expect((await store.page(id))!.live.total, 3);
      await undoAdd!();
      p = (await store.page(id))!;
      expect(p.live.steps.map((s) => s.title), ['Gym', 'Call mom']);
    });

    test('moving the plan takes open steps and reminders along', () async {
      final id = await add();
      final gym = (await store.page(id))!.live.steps.first;
      await _finish(db, gym.taskId!);
      final undo = await store.moveTo(id, DateTime(2026, 12, 12));
      final p = (await store.page(id))!;
      expect(p.live.steps.map((s) => s.at), [
        DateTime(2026, 12, 9, 18),
        DateTime(2026, 12, 12, 20),
      ]);
      expect(p.reminders.single.scheduledAt, DateTime(2026, 12, 12, 22));
      await undo!();
      final back = (await store.page(id))!;
      expect(back.live.steps.last.at, DateTime(2026, 12, 9, 20));
      expect(back.reminders.single.scheduledAt, DateTime(2026, 12, 9, 22));
    });

    test('the rest moves to tomorrow and the plan remembers it', () async {
      final id = await add();
      final late = DateTime(2026, 12, 9, 23);
      final undo = await store.moveRest(id, late);
      var p = (await store.page(id))!;
      expect(p.live.total, 0);
      expect(p.moved.map((s) => s.at), [
        DateTime(2026, 12, 10, 18),
        DateTime(2026, 12, 10, 20),
      ]);
      await undo!();
      p = (await store.page(id))!;
      expect((p.live.total, p.moved.length), (2, 0));
    });

    test('using it again makes a fresh plan on the new day', () async {
      final id = await add();
      for (final s in (await store.page(id))!.live.steps) {
        await _finish(db, s.taskId!);
      }
      await store.setLead(id, 5);
      final (again, undo) = (await store.again(id, DateTime(2026, 12, 15)))!;
      final p = (await store.page(again))!;
      expect((p.live.done, p.live.total), (0, 2));
      expect(p.live.steps.first.at, DateTime(2026, 12, 15, 18));
      expect(p.live.lead, const Duration(minutes: 5));
      await undo();
      expect(await store.page(again), isNull);
      expect(await store.page(id), isNotNull);
    });

    test('deleting keeps finished work, and Undo brings it all back', () async {
      final id = await add();
      final steps = (await store.page(id))!.live.steps;
      await _finish(db, steps.first.taskId!);
      final undo = await store.delete(id, andSteps: true);
      expect(await store.page(id), isNull);
      expect((await db.select(db.taskTable).get()).single.title, 'Gym');
      expect(await db.select(db.reminderTable).get(), isEmpty);
      await undo!();
      final p = (await store.page(id))!;
      expect((p.live.total, p.reminders.length), (2, 1));
      // Or only the plan goes.
      await store.delete(id, andSteps: false);
      expect(await db.select(db.taskTable).get(), hasLength(2));
    });
  });

  group('screens', () {
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 6; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    Future<void> pump(
      WidgetTester t,
      String at, {
      bool dark = false,
      double scale = 1,
      Size size = const Size(400, 900),
    }) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final router = GoRouter(
        initialLocation: at,
        routes: [
          GoRoute(
            path: '/your-plans',
            builder: (_, _) => YourPlansScreen(clock: now),
            routes: [
              GoRoute(
                path: 'plan',
                builder: (_, s) => PlanPageScreen(
                  id: s.uri.queryParameters['id']!,
                  focus: int.tryParse(s.uri.queryParameters['focus'] ?? ''),
                  clock: now,
                ),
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
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }

    testWidgets('no plans yet: it says what lives here and starts one', (
      t,
    ) async {
      await pump(t, '/your-plans');
      await t.tap(find.text('Tracks'));
      await settle(t);
      expect(find.text('Your plans will live here'), findsOneWidget);
      expect(find.text('Write a plan'), findsOneWidget);
      await close(t);
    });

    testWidgets('now, coming up and past; a tap opens the whole plan', (
      t,
    ) async {
      await t.runAsync(() async {
        await add();
        await add(_plan(date: '2026-12-11', title: 'Friday'));
        await add(_plan(date: '2026-12-02', title: 'Old one'));
      });
      await pump(t, '/your-plans');
      await t.tap(find.text('Tracks'));
      await settle(t);
      double y(String s) => t.getTopLeft(find.text(s)).dy;
      expect(y('RUNNING') < y('Your evening'), isTrue);
      expect(y('Your evening') < y('Friday'), isTrue);
      expect(y('PAST & ARCHIVED') < y('Old one'), isTrue);
      await t.tap(find.text('Old one'));
      await settle(t);
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('0 of 2 done'), findsOneWidget);
      expect(find.text('Gym'), findsOneWidget);
      expect(find.text('Lights out'), findsOneWidget);
      expect(find.text('Move the rest to tomorrow'), findsOneWidget);
      await close(t);
    });

    testWidgets('running plans are plain rows; a clash is fixed in a tap', (
      t,
    ) async {
      late String evening, swim;
      await t.runAsync(() async {
        evening = await add();
        await store.setDays(evening, 5);
        swim = await add({
          'title': 'Swim',
          'items': [
            {
              'kind': 'todo',
              'title': 'Pool',
              'date': '2026-12-09',
              'time': '18:15',
              'minutes': 30,
            },
          ],
        });
      });
      await pump(t, '/your-plans');
      await t.tap(find.text('Tracks'));
      await settle(t);
      expect(find.byKey(ValueKey('plan_tile_$evening')), findsOneWidget);
      expect(find.textContaining('Day 1 of 5'), findsOneWidget);
      expect(find.text('RUNNING'), findsOneWidget);
      final fix = find.byKey(ValueKey('plans_clash_fix_$swim'));
      expect(fix, findsOneWidget);
      await t.tap(fix);
      await settle(t);
      expect(find.text('Swim moved 30 min later'), findsOneWidget);
      expect(find.byKey(ValueKey('plans_clash_fix_$swim')), findsNothing);
      await close(t);
    });

    testWidgets('100+ plans load in parts', (t) async {
      await t.runAsync(() async {
        for (var i = 0; i < 101; i++) {
          final d = DateTime(2026, 12, 8 - i);
          await add(
            _plan(
              date:
                  '${d.year}-${d.month.toString().padLeft(2, '0')}-'
                  '${d.day.toString().padLeft(2, '0')}',
              title: 'Plan $i',
            ),
          );
        }
      });
      await pump(t, '/your-plans');
      await t.tap(find.text('Tracks'));
      await settle(t);
      final more = find.byKey(const ValueKey('plans_earlier'));
      await t.scrollUntilVisible(
        more,
        600,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('your_plans')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Plan 40'), findsNothing);
      await t.drag(
        find.byKey(const ValueKey('your_plans')),
        const Offset(0, -180),
      );
      await settle(t);
      await t.tap(more);
      await settle(t);
      expect(find.text('Plan 40'), findsOneWidget);
      expect(t.takeException(), isNull);
      await close(t);
    });

    testWidgets('the tapped step is lit, then lets go; a tap changes it', (
      t,
    ) async {
      late int step;
      late String id;
      await t.runAsync(() async {
        id = await add();
        step = (await store.page(id))!.live.steps.last.taskId!;
      });
      await pump(t, planRoute(id, step: step));
      // It scrolls into view first (the page is taller with "Break it down").
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('spotlight_lit')), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(find.byKey(const ValueKey('spotlight_lit')), findsNothing);

      await t.tap(find.byKey(ValueKey('plan_step_$step')));
      await t.pumpAndSettle();
      await t.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('buddy_edit_title')),
          matching: find.byType(EditableText),
        ),
        'Call dad',
      );
      await t.tap(find.byKey(const ValueKey('buddy_edit_save')));
      await t.pump(const Duration(milliseconds: 400));
      await settle(t);
      expect(find.text('Call dad'), findsOneWidget);
      await close(t);
    });

    testWidgets('knobs: later in one tap, then run it for 3 days', (t) async {
      late String id;
      await t.runAsync(() async => id = await add());
      await pump(t, planRoute(id));
      final knobs = find.byKey(const ValueKey('plan_knobs'));
      await t.ensureVisible(knobs);
      await t.tap(find.byKey(const ValueKey('knob_later')));
      await settle(t);
      expect(find.textContaining('6:15 pm'), findsWidgets);
      expect(find.text('15 min later'), findsOneWidget);

      await t.ensureVisible(find.byKey(const ValueKey('knob_days_more')));
      await t.tap(find.byKey(const ValueKey('knob_days_more')));
      await settle(t);
      expect(find.textContaining('3 days', findRichText: true), findsOneWidget);
      expect(find.textContaining('Day 1 of 3'), findsWidgets);
      await close(t);
    });

    testWidgets('break a step down, tick a part, edit the parts', (t) async {
      late int gym;
      late String id;
      await t.runAsync(() async {
        id = await add();
        gym = (await store.page(id))!.live.steps.first.taskId!;
      });
      await pump(t, planRoute(id));
      await t.ensureVisible(find.byKey(ValueKey('plan_split_$gym')));
      await t.tap(find.byKey(ValueKey('plan_split_$gym')));
      await settle(t);
      expect(find.text('Warm-up'), findsOneWidget);
      expect(find.byKey(ValueKey('plan_split_$gym')), findsNothing);

      await t.ensureVisible(find.byKey(ValueKey('plan_part_${gym}_0')));
      await t.tap(find.byKey(ValueKey('plan_part_${gym}_0')));
      await settle(t);
      expect(find.text('1 of 5 parts'), findsOneWidget);

      await t.ensureVisible(find.byKey(ValueKey('plan_parts_edit_$gym')));
      await t.tap(find.byKey(ValueKey('plan_parts_edit_$gym')));
      await t.pumpAndSettle();
      await t.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('plan_parts_text')),
          matching: find.byType(EditableText),
        ),
        'Warm-up · 10 min\nSquats · 30 min',
      );
      await t.tap(find.byKey(const ValueKey('plan_parts_save')));
      await t.pump(const Duration(milliseconds: 400));
      await settle(t);
      // The tick is kept, and the step grows to fit its parts.
      expect(find.text('1 of 2 parts'), findsOneWidget);
      expect(find.textContaining('40 min'), findsWidgets);
      await close(t);
    });

    testWidgets('pause, resume, stop lifecycle with Undo and shelves', (
      t,
    ) async {
      late String id;
      late PlanUndo undoPause;
      await t.runAsync(() async {
        id = await add();
        undoPause = (await store.setStatus(id, 'paused'))!;
        final paused = (await store.all()).single;
        expect(paused.isPaused, isTrue);
        expect(planShelf(paused, now), PlanShelf.paused);

        await undoPause();
        final active = (await store.all()).single;
        expect(active.isActive, isTrue);
        expect(planShelf(active, now), PlanShelf.now);

        await store.setStatus(id, 'stopped');
        final stopped = (await store.all()).single;
        expect(stopped.isStopped, isTrue);
        expect(planShelf(stopped, now), PlanShelf.past);
      });

      await pump(t, planRoute(id));
      expect(
        find.byKey(const ValueKey('plan_status_banner_stopped')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('plan_resume_btn')), findsOneWidget);
      await close(t);
    });

    for (final dark in [false, true]) {
      testWidgets('fits at 320 px and text 2.0 (dark=$dark)', (t) async {
        late String id;
        await t.runAsync(() async => id = await add());
        await pump(
          t,
          planRoute(id),
          dark: dark,
          scale: 2,
          size: const Size(320, 700),
        );
        expect(t.takeException(), isNull);
        await close(t);
        await pump(
          t,
          '/your-plans',
          dark: dark,
          scale: 2,
          size: const Size(320, 700),
        );
        expect(t.takeException(), isNull);
        await close(t);
      });
    }
  });
}
