import 'package:ascent/core/buddy/buddy_plan.dart';
import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/features/buddy/buddy_look.dart';
import 'package:ascent/features/buddy/buddy_plan_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('quick tweaks change the times on the card', () {
    Map<String, dynamic> row(String title, String time, int minutes) => {
      'kind': 'todo',
      'title': title,
      'date': '2026-12-09',
      'time': time,
      'minutes': minutes,
    };
    final plan = {
      'items': [row('Gym', '18:00', 60), row('DSA', '19:00', 60)],
    };
    String at(Map<String, dynamic> p, String title) =>
        planItems(p).firstWhere((i) => i['title'] == title)['time'] as String;

    test('later moves every row, fixed times too', () {
      final p = planTweaked(plan, planTweakLater)!;
      expect(at(p, 'Gym'), '18:30');
      expect(at(p, 'DSA'), '19:30');
      expect(p['change'], 'Starting 30 min later');
      expect(
        planTweaked(plan, 'Start 45 min later')!['change'],
        contains('45'),
      );
    });

    test('lighter trims and pulls back-to-back rows up', () {
      final p = planTweaked(plan, planTweakLighter)!;
      expect(planItems(p).first['minutes'], 45);
      expect(at(p, 'DSA'), '18:45');
      expect(planSummary(p), contains('ends 7:30 pm'));
    });

    test('a break goes in the middle and pushes the rest back', () {
      final p = planTweaked(plan, planTweakBreak)!;
      expect(at(p, 'Break'), '19:00');
      expect(at(p, 'DSA'), '19:15');
      expect(planTweaked(plan, 'Gym'), isNull);
    });
  });

  test('tap answers come off the last line', () {
    final (body, replies) = splitQuickReplies(
      'When do you want DSA?\n[[Before 9 | After dinner||Not sure]]',
    );
    expect(body, 'When do you want DSA?');
    expect(replies, ['Before 9', 'After dinner', 'Not sure']);
    // Only a trailing marker counts, and at most four answers.
    expect(splitQuickReplies('Use [[x]] here, ok?').$2, isEmpty);
    expect(splitQuickReplies('Pick\n[[a|b|c|d|e]]').$2, ['a', 'b', 'c', 'd']);
  });

  test('a plan reads as a count, its length and when it ends', () {
    final plan = {
      'items': [
        {'title': 'DSA', 'date': '2026-12-09', 'time': '19:15', 'minutes': 60},
        {'title': 'Gym', 'date': '2026-12-09', 'time': '18:00', 'minutes': 45},
        {'title': 'Call mom', 'date': '2026-12-09'},
      ],
    };
    expect(planSummary(plan), '3 things · 1 h 45 min · ends 8:15 pm');
    expect(planUntilLabel(planItems(plan).first), 'until 6:45 pm');
    expect(planUntilLabel({'title': 'Call mom'}), isNull);
    expect(planLengthLabel(45), '45 min');
    expect(planLengthLabel(120), '2 h');
    expect(planItems(plan).map((i) => i['title']), ['Gym', 'DSA', 'Call mom']);
    expect(planSummary({'items': const []}), '0 things');
    expect(planTimeLabel('7:05'), '7:05 am');
    expect(planTimeLabel(null), 'Any time');
    expect(parseHm('25:00'), isNull);
  });

  test('repeats read naturally', () {
    expect(repeatLabel([1, 2, 3, 4, 5, 6, 7]), 'every day');
    expect(repeatLabel([5, 4, 3, 2, 1]), 'on weekdays');
    expect(repeatLabel([1, 3, 5]), 'on Mon, Wed and Fri');
    expect(
      repeatDays({
        'repeat': [5, 1, 9, 'x'],
      }),
      [1, 5],
    );
  });

  testWidgets('plan card and draft fit at 320 px, text 2.0, dark', (t) async {
    t.view.physicalSize = const Size(320, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final plan = {
      'title': 'A long evening plan with a long name',
      'items': [
        for (var i = 0; i < 6; i++)
          {
            'kind': i == 5 ? 'reminder' : 'todo',
            'title': 'Something with quite a long title $i',
            'date': '2026-12-09',
            'time': '1${i + 2}:30',
            'minutes': 45,
            if (i == 0) 'repeat': [1, 3, 5],
          },
      ],
    };
    await t.pumpWidget(
      MaterialApp(
        theme: AscentTheme.dark(),
        builder: (context, c) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: c!,
        ),
        home: BuddyLook(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: ListView(
              children: [
                BuddyDraftBar(plan: plan),
                BuddyPlanCard(
                  plan: plan,
                  applied: false,
                  onApply: () {},
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('buddy_draft_toggle')));
    await t.pump(const Duration(milliseconds: 400));
    expect(t.takeException(), isNull);
    expect(find.textContaining('repeats on Mon, Wed and Fri'), findsWidgets);
  });

  testWidgets('a new version morphs: old time fades, removed rows fold, '
      'swipe removes', (t) async {
    Map<String, dynamic> item(String title, String time) => {
      'kind': 'todo',
      'title': title,
      'date': '2026-12-09',
      'time': time,
      'minutes': 30,
    };
    final before = {
      'items': [item('Gym', '18:00'), item('Read', '19:00')],
    };
    final after = {
      'title': 'Tonight',
      'change': 'Moved gym to 7 pm',
      'items': [item('Gym', '19:00'), item('DSA', '20:00')],
    };
    Map<String, dynamic>? changed;
    await t.pumpWidget(
      MaterialApp(
        theme: AscentTheme.light(),
        home: BuddyLook(
          child: Scaffold(
            body: ListView(
              children: [
                BuddyPlanCard(
                  plan: after,
                  previous: before,
                  version: 2,
                  applied: false,
                  onApply: () {},
                  onChanged: (p) => changed = p,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 50));
    expect(find.text('Plan · v2'), findsOneWidget);
    expect(find.text('Moved gym to 7 pm'), findsOneWidget);
    expect(find.text('6:00 pm'), findsOneWidget); // Gym's old time
    final gone = find.byKey(const ValueKey('buddy_plan_gone_read'));
    expect(gone, findsOneWidget);
    await t.pump(const Duration(milliseconds: 1500));
    expect(t.getSize(gone).height, 0);

    await t.drag(
      find.byKey(const ValueKey('buddy_plan_swipe_dsa')),
      const Offset(-500, 0),
    );
    await t.pumpAndSettle();
    expect(changed?['change'], 'You removed DSA');
    expect(planItems(changed!).map((i) => i['title']), ['Gym']);
  });
}
