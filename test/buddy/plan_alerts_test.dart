import 'package:ascent/core/buddy/buddy_plan_writer.dart';
import 'package:ascent/core/buddy/buddy_plans.dart';
import 'package:ascent/core/buddy/plan_alert_actions.dart';
import 'package:ascent/core/notifications/notification_copy.dart';
import 'package:ascent/core/buddy/plan_alerts.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _todo(String title, String time, int minutes) => {
  'kind': 'todo',
  'title': title,
  'date': '2026-12-09',
  'time': time,
  'minutes': minutes,
};

final _plan = {
  'title': 'Your evening',
  'items': [
    _todo('Gym', '18:00', 45),
    _todo('DSA', '19:00', 60),
    _todo('Read', '20:30', 30),
  ],
};

void main() {
  clubbing();
  late AppDatabase db;
  late BuddyPlans store;
  final now = DateTime(2026, 12, 9, 17);
  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    store = BuddyPlans(db, clock: () => now);
    await BuddyPlanWriter(db, clock: () => now).add(_plan);
  });
  tearDown(() => db.close());

  Future<LivePlan> live() async {
    final rows = await store.between(
      DateTime(2026, 12, 9),
      DateTime(2026, 12, 10),
    );
    return store.live(rows.single);
  }

  test('a heads-up 10 min before each step, with what comes after', () async {
    final alerts = planAlerts([await live()], now);
    expect(alerts.map((a) => a.at), [
      DateTime(2026, 12, 9, 17, 50),
      DateTime(2026, 12, 9, 18, 50),
      DateTime(2026, 12, 9, 20, 20),
    ]);
    expect(alerts.first.copy.title, 'Gym in 10 min');
    expect(alerts.first.copy.body, '45 min · then DSA at 7:00 pm');
    expect(alerts.last.copy.body, '30 min · last one in your evening');
    expect(alerts.first.actions, [planActionLater, planActionSkip]);
    expect(alerts.first.payload, startsWith('/things?focus='));
    // App lock hides what it is.
    final hidden = planAlerts([await live()], now, redact: true).first;
    expect(
      (hidden.copy.title, hidden.copy.body),
      ('Next in your plan', 'Open Ascent to see it'),
    );
    // Past steps get none; one about to start is told now.
    final late = planAlerts([await live()], DateTime(2026, 12, 9, 18, 55));
    expect(late.first.copy.title, 'DSA in 4 min');
    expect(late, hasLength(2));
    // Its heads-up already came at 6:50: not announced twice.
    expect(
      planAlerts(
        [await live()],
        DateTime(2026, 12, 9, 18, 55),
        sent: [DateTime(2026, 12, 9, 18, 50)],
      ).single.copy.title,
      'Read in 10 min',
    );
  });

  test('+15 min moves this step and the rest', () async {
    final p = await live();
    final gym = p.steps.first.taskId!;
    final shift = replanRest(p, gym, planActionLater, now)!;
    expect(shift.times.values, [
      DateTime(2026, 12, 9, 18, 15),
      DateTime(2026, 12, 9, 19, 15),
      DateTime(2026, 12, 9, 20, 45),
    ]);
    expect(shift.note, 'Gym moved to 6:15 pm, the rest 15 min later');
  });

  test('Skip sends it to tomorrow and pulls the rest up', () async {
    final p = await live();
    final gym = p.steps.first.taskId!;
    final shift = replanRest(
      p,
      gym,
      planActionSkip,
      DateTime(2026, 12, 9, 17, 55),
    )!;
    expect(shift.times[gym], DateTime(2026, 12, 10, 18));
    // DSA pulls up by Gym's 45 min; Read follows DSA without a clash.
    expect(shift.times[p.steps[1].taskId], DateTime(2026, 12, 9, 18, 15));
    expect(shift.times[p.steps[2].taskId], DateTime(2026, 12, 9, 19, 45));
    expect(shift.note, 'Skipped Gym. DSA moved to 6:15 pm.');
  });

  test('the buttons change the day and the plan’s count', () async {
    final p = await live();
    final payload = planAlerts([p], now).first.payload;
    DateTime clock() => DateTime(2026, 12, 9, 17, 50);
    expect(
      await applyPlanAction(db, planActionSkip, payload, clock: clock),
      'Skipped Gym. DSA moved to 6:15 pm.',
    );
    final after = await live();
    expect(after.total, 2);
    expect(after.upNext(clock())?.title, 'DSA');
    expect(after.upNext(clock())?.at, DateTime(2026, 12, 9, 18, 15));
    final gym = await db.taskDao.getTaskById(p.steps.first.taskId!);
    expect(gym!.plannedDate, DateTime(2026, 12, 10, 18));
    // Gone plan or bad payload: nothing happens.
    expect(await applyPlanAction(db, planActionLater, '/things'), isNull);
  });
}

void clubbing() {
  PlanAlert at(int h, int m, String what) => PlanAlert(
    at: DateTime(2026, 12, 9, h, m),
    copy: NotificationCopy(what, const [], ''),
    payload: '/things',
    actions: const [planActionLater],
    what: what,
  );

  test(
    'heads-ups that come together ring once; one alone keeps its buttons',
    () {
      final out = clubPlanAlerts([
        at(18, 50, 'Gym at 7:00 pm · Fitness'),
        at(18, 55, 'DSA at 7:05 pm · Interview prep'),
        at(20, 0, 'Read at 8:10 pm · Evening'),
      ]);
      expect(out.length, 2);
      expect(out.first.copy.title, '2 plan steps coming up');
      expect(
        out.first.copy.body,
        'Gym at 7:00 pm · Fitness\nDSA at 7:05 pm · Interview prep',
      );
      expect(out.first.actions, isEmpty);
      expect(out.first.payload, '/your-plans');
      expect(out.last.actions, [planActionLater]);
      expect(clubPlanAlerts(const []), isEmpty);
    },
  );
}
