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
    expect(live.current?.title, 'Gym');
    expect(planStripLine(live, now), 'Next: Gym · 6:00 pm');

    await _done(db, live.steps.first.taskId!);
    live = await store.live(rows.single);
    expect((live.done, live.total, live.current?.title), (1, 2, 'DSA'));
    expect(live.next, isNull);

    await writer.remove(receipt);
    expect(await store.between(day, day.add(const Duration(days: 1))), isEmpty);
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
      expect(find.text('Next: Gym · 6:00 pm'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
