import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/buddy/buddy_invite.dart';
import 'package:ascent/core/buddy/buddy_plan.dart';
import 'package:ascent/core/buddy/buddy_plans.dart';
import 'package:ascent/core/buddy/buddy_pulse.dart';
import 'package:ascent/core/buddy/plan_checks.dart';
import 'package:ascent/core/buddy/plan_record.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/buddy/buddy_look.dart';
import 'package:ascent/features/buddy/buddy_plan_views.dart';
import 'package:ascent/shared/widgets/live_rotator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _row(String title, String time, int minutes) => {
  'kind': 'todo',
  'title': title,
  'date': '2026-12-09',
  'time': time,
  'minutes': minutes,
};

LivePlan _plan(DateTime start, List<(String, bool, int)> steps) => LivePlan(
  row: BuddyPlanRow(
    id: 'p${start.millisecondsSinceEpoch}',
    title: 'Your evening',
    startsAt: start,
    endsAt: start.add(const Duration(hours: 2)),
    plan: '{}',
    receipt: '{}',
    createdAt: start,
    updatedAt: start,
  ),
  steps: [
    for (final (title, done, hour) in steps)
      PlanStep(
        title: title,
        at: DateTime(start.year, start.month, start.day, hour),
        minutes: 30,
        done: done,
      ),
  ],
);

void main() {
  final now = DateTime(2026, 12, 9, 17);

  group('Buddy’s checks', () {
    test('a clean plan reads as good', () {
      final checks = planChecks({
        'items': [_row('Gym', '18:00', 45), _row('DSA', '19:00', 60)],
      }, now);
      expect(checks.every((c) => c.level == CheckLevel.good), isTrue);
      expect(checks.map((c) => c.text), contains('Done by 8:00 pm'));
    });

    test('overlaps are caught and lined up', () {
      final plan = {
        'items': [_row('Gym', '18:00', 60), _row('DSA', '18:45', 60)],
      };
      final c = planChecks(plan, now).first;
      expect(c.text, 'Gym and DSA overlap by 15 min');
      expect(c.fix, CheckFix.pack);
      final fixed = planFixed(plan, CheckFix.pack, now)!;
      expect(planItems(fixed).last['time'], '19:00');
      expect(
        planChecks(fixed, now).where((c) => c.level == CheckLevel.warn),
        isEmpty,
      );
    });

    test('long stretches, wind-down and lateness each get a fix', () {
      final long = {
        'items': [_row('A', '20:00', 90), _row('B', '21:30', 60)],
      };
      final checks = planChecks(long, DateTime(2026, 12, 9, 20, 30));
      final fixes = {for (final c in checks) c.fix};
      expect(fixes, containsAll([CheckFix.addBreak, CheckFix.lighter]));
      expect(fixes, contains(CheckFix.later));
      final fromNow = planFixed(
        long,
        CheckFix.later,
        DateTime(2026, 12, 9, 20, 32),
      )!;
      expect(planItems(fromNow).first['time'], '20:35');
      expect(planLoad(long), (150, 150));
    });
  });

  test('the record is personal: kept, streak, best time, what slips', () {
    final today = DateTime(2026, 12, 9, 22);
    final r = planRecord([
      _plan(DateTime(2026, 12, 8, 18), [
        ('Gym', true, 18),
        ('DSA', true, 19),
        ('Read', false, 20),
      ]),
      _plan(DateTime(2026, 12, 9, 7), [
        ('Gym', true, 7),
        ('Run', true, 8),
        ('Read', false, 9),
        ('Mail', true, 10),
      ]),
    ], today);
    expect(r.plans, 2);
    expect(r.kept, 1);
    expect(r.streak, 1);
    expect(r.oftenUndone, 'Read');
    expect(r.bestWindow, 'mornings');
    expect(r.lines.first, 'You kept 1 of your last 2 plans');
    expect(planRecord(const [], today).lines, isEmpty);
  });

  test('live facts lead with what matters now', () {
    final p = BuddyPulse(
      now: DateTime(2026, 12, 9, 18),
      tasks: [
        PulseTask(id: 1, title: 'Gym', at: DateTime(2026, 12, 9, 17)),
        PulseTask(id: 2, title: 'Read', at: DateTime(2026, 12, 9, 20)),
      ],
      waterMl: 500,
    );
    final f = buddyFacts(
      p,
      planLine: 'Your evening · 0 of 2 done',
      record: const ['3 days in a row you kept your plan'],
    );
    expect(f.map((x) => x.kind), [
      FactKind.plan,
      FactKind.slipped,
      FactKind.next,
      FactKind.free,
      FactKind.water,
      FactKind.record,
    ]);
    // Gym was missed at 5, so Read is what's next.
    expect((f[1].detail, f[2].text), ('Gym', 'Next: Read'));
    expect(f[2].detail, '8:00 pm');
    expect(f[3].text, '3 h 30 min free this evening');
    expect(f[4].text, '1.5 L of water to go');
  });

  test('with everything missed, nothing is called next or done', () {
    final f = buddyFacts(
      BuddyPulse(
        now: DateTime(2026, 12, 9, 12, 43),
        tasks: [
          PulseTask(id: 1, title: 'Grilling', at: DateTime(2026, 12, 9, 7)),
        ],
      ),
    );
    final kinds = f.map((x) => x.kind);
    expect(kinds, contains(FactKind.slipped));
    expect(kinds, isNot(contains(FactKind.next)));
    expect(kinds, isNot(contains(FactKind.done)));
  });

  testWidgets('the ticker turns by itself and on a tap, and holds still '
      'with reduce motion', (t) async {
    Widget app({bool still = false}) => MaterialApp(
      theme: AscentTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: const Scaffold(
          body: LiveRotator(
            hold: Duration(seconds: 2),
            children: [Text('one'), Text('two')],
          ),
        ),
      ),
    );
    await t.pumpWidget(app());
    expect(find.text('one'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
    expect(find.text('two'), findsOneWidget);
    await t.tap(find.text('two'));
    await t.pumpAndSettle();
    expect(find.text('one'), findsOneWidget);

    await t.pumpWidget(Container());
    await t.pumpWidget(app(still: true));
    await t.pump(const Duration(seconds: 5));
    expect(find.text('one'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('the brief shows the numbers and fixes in one tap '
        '(${dark ? 'dark' : 'light'}, 320 px, text 2)', (t) async {
      t.view.physicalSize = const Size(320, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      Map<String, dynamic>? fixed;
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 1400),
              textScaler: TextScaler.linear(2),
            ),
            child: BuddyLook(
              child: Scaffold(
                body: SingleChildScrollView(
                  child: BuddyPlanBrief(
                    now: now,
                    plan: {
                      'items': [
                        _row('Gym', '18:00', 60),
                        _row('DSA', '18:45', 60),
                      ],
                    },
                    onFix: (p) => fixed = p,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(t.takeException(), isNull);
      expect(find.text('1 h 45 min'), findsNothing);
      expect(find.text('2 h'), findsOneWidget);
      expect(find.text('PLANNED'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('buddy_fix_pack')));
      expect(fixed?['change'], 'Lined them up');
    });
  }
}
