import 'package:ascent/core/buddy/buddy_plan.dart';
import 'package:ascent/core/buddy/local_planner.dart';
import 'package:flutter_test/flutter_test.dart';

List<Map<String, dynamic>> _items(LocalPlanner p) => planItems(p.plan!);

void main() {
  test('evening: typed things fill the draft, fixed times are kept', () {
    final p = LocalPlanner(
      now: DateTime(2026, 12, 9, 16),
      request: 'Plan my evening',
      suggestions: const ['Read 20 min', 'Gym'],
      busy: [(DateTime(2026, 12, 9, 18), DateTime(2026, 12, 9, 18, 45))],
    );
    expect(p.turns.last.text, contains('your evening'));
    expect(p.turns.last.replies, ['Read 20 min', 'Gym']);

    p.answer('DSA 1h, call mom at 8pm');
    expect(p.ready, isFalse);
    expect(_items(p).map((i) => i['title']), ['Call mom', 'DSA']);
    expect(p.turns.last.text, startsWith('Got it: DSA, Call mom'));
    expect(p.turns.last.replies.last, LocalPlanner.done);

    p.answer(LocalPlanner.done);
    expect(p.ready, isTrue);
    final items = _items(p);
    // DSA goes into the first free gap from 5 pm, before the booked 6 pm.
    expect(items.first, containsPair('time', '17:00'));
    expect(items.first, containsPair('title', 'DSA'));
    expect(items.last, containsPair('time', '20:00'));
    expect(p.turns.last.role, 'plan');
  });

  test('asks how long, then when you think best; longest first early', () {
    final p = LocalPlanner(
      now: DateTime(2026, 12, 9, 10),
      request: 'Plan tomorrow',
    );
    p.answer('gym and study');
    p.answer('That’s all');
    expect(p.turns.last.text, 'How long for Gym?');
    p.answer('1 h');
    expect(p.turns.last.text, 'How long for Study?');
    p.answer('2 h');
    expect(p.turns.last.text, 'When do you think best?');
    p.answer('Early on');
    final items = _items(p);
    expect(items.map((i) => i['title']), ['Study', 'Gym']);
    expect(items.first, containsPair('date', '2026-12-10'));
    expect(items.first, containsPair('time', '09:00'));
    expect(items.first, containsPair('minutes', 120));
    expect(items.last, containsPair('time', '11:10'));
  });

  test('nothing to plan yet, picks drop away, later adds rebuild', () {
    final p = LocalPlanner(
      now: DateTime(2026, 12, 9, 9),
      request: 'Plan my day',
      suggestions: const ['Gym', 'Read'],
    );
    p.answer('That’s all');
    expect(p.turns.last.text, 'Tell me at least one thing to plan.');
    p.answer('Gym 45m');
    expect(p.turns.last.replies, ['Read', LocalPlanner.done]);
    p.answer('done');
    expect(p.ready, isTrue);
    final firstId = p.planId;

    p.answer('call bank 15m');
    expect(_items(p).map((i) => i['title']), containsAll(['Gym', 'Call bank']));
    expect(p.planId, isNot(firstId));
    expect(p.turns.where((t) => t.role == 'plan'), hasLength(1));

    // Changes from the card stick.
    final edited = withItems(p.plan!, [
      {..._items(p).first, 'minutes': 90},
    ]);
    p.edit(edited);
    expect(_items(p).single['minutes'], 90);
    expect(p.ready, isTrue);
  });
}
