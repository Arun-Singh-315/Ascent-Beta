import 'package:ascent/core/buddy/buddy_plan_writer.dart';
import 'package:ascent/core/buddy/buddy_plans.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/home/widgets/home_now_card.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:ascent/app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _plan() => {
  'title': 'Your evening',
  'items': [
    {
      'kind': 'todo',
      'title': 'Gym',
      'date': '2026-12-09',
      'time': '18:00',
      'minutes': 45,
    },
    {
      'kind': 'todo',
      'title': 'DSA',
      'date': '2026-12-09',
      'time': '19:00',
      'minutes': 60,
    },
  ],
};

/// Ticks a to-do off (timed ones normally finish through focus).
Future<void> _done(AppDatabase db, int id) =>
    (db.update(db.taskTable)..where((t) => t.id.equals(id))).write(
      TaskTableCompanion(actualCompletedDate: Value(DateTime(2026, 12, 9))),
    );

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('adding a plan keeps it, with progress; Undo takes it away', () async {
    final now = DateTime(2026, 12, 9, 17);
    final writer = BuddyPlanWriter(db, clock: () => now);
    final receipt = await writer.add(_plan());
    final store = BuddyPlans(db, clock: () => now);
    final day = DateTime(2026, 12, 9);
    final rows = await store.between(day, day.add(const Duration(days: 1)));
    expect(rows, hasLength(1));
    expect(rows.single.id, receipt['plan']);
    expect(rows.single.startsAt, DateTime(2026, 12, 9, 18));
    expect(rows.single.endsAt, DateTime(2026, 12, 9, 20));

    var live = await store.live(rows.single);
    expect(live.steps.map((s) => s.title), ['Gym', 'DSA']);
    expect(planStripLine(live, now), 'Next: Gym at 6:00 pm');

    await _done(db, live.steps.first.taskId!);
    live = await store.live(rows.single);
    expect((live.done, live.total, live.upNext(now)?.title), (1, 2, 'DSA'));

    await writer.remove(receipt);
    expect(await store.between(day, day.add(const Duration(days: 1))), isEmpty);
  });

  test('"Next" is never a step already missed', () {
    PlanStep step(String title, int? hour, {int? minutes, bool done = false}) =>
        PlanStep(
          title: title,
          at: hour == null ? null : DateTime(2026, 12, 9, hour),
          minutes: minutes,
          done: done,
        );
    LivePlan plan(List<PlanStep> steps) => LivePlan(
      row: BuddyPlanRow(
        id: 'p',
        title: 'Today',
        startsAt: DateTime(2026, 12, 9, 7),
        endsAt: DateTime(2026, 12, 9, 20),
        receipt: '{}',
        plan: '{}',
        createdAt: DateTime(2026, 12, 9),
        updatedAt: DateTime(2026, 12, 9),
      ),
      steps: steps,
    );
    String at(LivePlan p, int hour, int minute) =>
        planNowLine(p, DateTime(2026, 12, 9, hour, minute));

    final p = plan([
      step('Grilling', 7, minutes: 30),
      step('Call mom', 9),
      step('Gym', 18, minutes: 45),
      step('Tidy desk', null),
    ]);
    expect(at(p, 6, 50), 'Next: Grilling at 7:00 am');
    // On while its time is, then missed.
    expect(at(p, 7, 20), 'Now: Grilling');
    expect(at(p, 7, 31), '1 missed · Next: Call mom at 9:00 am');
    expect(at(p, 9, 10), '1 missed · Now: Call mom');
    expect(at(p, 12, 43), '2 missed · Next: Gym at 6:00 pm');
    // Nothing timed is left: what can be done any time.
    expect(at(p, 19, 0), '3 missed · Next: Tidy desk');
    expect(
      at(plan([step('Gym', 7, done: true), step('DSA', 8)]), 9, 0),
      '1 missed',
    );
  });

  test('Home shows the plan under way, then a recap until midnight', () async {
    final now = DateTime(2026, 12, 9, 17);
    await BuddyPlanWriter(db, clock: () => now).add(_plan());
    final store = BuddyPlans(db, clock: () => now);
    final rows = await store.between(
      DateTime(2026, 12, 9),
      DateTime(2026, 12, 11),
    );
    final live = [for (final r in rows) await store.live(r)];
    expect(nowPlan(live, DateTime(2026, 12, 9, 17))?.title, 'Your evening');
    final late = DateTime(2026, 12, 9, 22);
    expect(isRecap(nowPlan(live, late)!, late), isTrue);
    expect(planStripLine(live.single, late), '2 still open: Gym, DSA.');
    expect(nowPlan(live, DateTime(2026, 12, 10, 8)), isNull);
    await _done(db, live.single.steps.first.taskId!);
    final half = await store.live(rows.single);
    expect(planStripLine(half, late), 'DSA is still open.');
    await _done(db, half.steps.last.taskId!);
    final done = await store.live(rows.single);
    expect(planStripLine(done, late), 'All done. Nice.');
  });

  for (final dark in [false, true]) {
    testWidgets('Home strip: plan, progress and what is next '
        '(320 px, text 2.0, dark=$dark)', (t) async {
      final now = DateTime(2026, 12, 9, 17);
      await t.runAsync(
        () => BuddyPlanWriter(db, clock: () => now).add(_plan()),
      );
      final store = BuddyPlans(db, clock: () => now);
      final live = (await t.runAsync(() async {
        final rows = await store.between(
          DateTime(2026, 12, 9),
          DateTime(2026, 12, 10),
        );
        return store.live(rows.single);
      }))!;
      t.view.physicalSize = const Size(320, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [buddyNowPlanProvider.overrideWithValue(live)],
          child: MaterialApp(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (context, c) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: c!,
            ),
            home: Scaffold(body: HomePlanStrip(clock: now)),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('home_plan_strip')), findsOneWidget);
      expect(find.text('Your evening · 0 of 2'), findsOneWidget);
      expect(find.text('Next: Gym at 6:00 pm'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
