import 'package:ascent/core/buddy/buddy_plan.dart';
import 'package:ascent/core/buddy/local_planner.dart';
import 'package:flutter_test/flutter_test.dart';

List<Map<String, dynamic>> _items(LocalPlanner p) => planItems(p.plan!);
Map<String, dynamic> _item(LocalPlanner p, String title) =>
    _items(p).firstWhere((i) => i['title'] == title);

void main() {
  test('a plan comes first: things in the request plan straight away', () {
    final p = LocalPlanner(
      now: DateTime(2026, 12, 9, 16),
      request: 'Plan my evening: DSA 1h, call mom at 8pm',
      busy: [(DateTime(2026, 12, 9, 18), DateTime(2026, 12, 9, 18, 45))],
    );
    expect(p.ready, isTrue);
    // DSA takes the first free gap from 5 pm; call mom keeps 8 pm.
    expect(_item(p, 'DSA'), containsPair('time', '17:00'));
    expect(_item(p, 'Call mom'), containsPair('time', '20:00'));
    expect(p.turns.last.text, contains('your evening'));
    expect(p.turns.last.replies, contains(LocalPlanner.later));
    expect(p.turns.where((t) => t.role == 'plan'), hasLength(1));
  });

  test('just "plan my day" asks once, then plans from the answer', () {
    final p = LocalPlanner(
      now: DateTime(2026, 12, 9, 9),
      request: 'Plan my day',
      suggestions: const ['Gym', 'Read'],
    );
    expect(p.ready, isFalse);
    expect(p.turns.last.text, startsWith('What has to happen today?'));
    expect(p.turns.last.replies, ['Gym', 'Read']);
    p.answer('Gym');
    expect(p.ready, isTrue);
    expect(_item(p, 'Gym'), containsPair('minutes', 30));
    // "Plan tomorrow with me" is not a thing to do.
    final q = LocalPlanner(
      now: DateTime(2026, 12, 9, 9),
      request: 'Plan tomorrow with me',
    );
    expect(q.ready, isFalse);
  });

  test('chatting changes it: each change is a new version with a note', () {
    final p = LocalPlanner(
      now: DateTime(2026, 12, 9, 9),
      request: 'Plan my day: gym 45m, dsa 1h, read',
    );
    String said(String text) {
      p.answer(text);
      return p.plan!['change'] as String;
    }

    expect(said('move gym to 7pm'), 'Moved Gym to 7:00 pm');
    expect(_item(p, 'Gym'), containsPair('time', '19:00'));
    expect(said('dsa 2h'), 'Dsa is now 2 h');
    expect(_item(p, 'Dsa'), containsPair('minutes', 120));
    expect(said('drop read'), 'Removed Read');
    expect(_items(p).map((i) => i['title']), isNot(contains('Read')));
    expect(said('add call bank 15m'), 'Added Call bank');
    expect(said(LocalPlanner.addBreak), 'Added a 15 min break');
    final before = _item(p, 'Dsa')['minutes'] as int;
    expect(said(LocalPlanner.lighter), 'Trimmed each block a little');
    expect(_item(p, 'Dsa')['minutes'], lessThan(before));
    final start = _item(p, 'Dsa')['time'];
    expect(said(LocalPlanner.later), 'Starting 30 min later');
    expect(_item(p, 'Dsa')['time'], isNot(start));
    expect(p.turns.where((t) => t.role == 'plan').length, 8);
    expect(p.turns.last.text, 'Starting 30 min later.');
  });

  test('nonsense is asked about, not added; card edits keep the version', () {
    final p = LocalPlanner(
      now: DateTime(2026, 12, 9, 9),
      request: 'Plan my day: gym',
    );
    final id = p.planId;
    p.answer('   ');
    p.answer('!!!');
    expect(p.turns.last.text, startsWith('Didn’t catch that'));
    p.edit(
      withItems(p.plan!, [
        {..._items(p).single, 'minutes': 90},
      ]),
    );
    expect(_items(p).single['minutes'], 90);
    expect(p.planId, id);
    expect(p.turns.where((t) => t.role == 'plan'), hasLength(1));
  });

  test('quick changes still move rows after you edit the card', () {
    final p = LocalPlanner(
      now: DateTime(2026, 12, 9, 16),
      request: 'Plan my evening: gym 1h, call mom at 8pm',
    );
    // A card edit pins every row to its time.
    p.edit(p.plan!);
    final gym = _item(p, 'Gym')['time'];
    p.answer(LocalPlanner.later);
    expect(_item(p, 'Gym')['time'], isNot(gym));
    expect(_item(p, 'Call mom'), containsPair('time', '20:30'));
    p.answer(LocalPlanner.lighter);
    expect(_item(p, 'Gym')['minutes'], 45);
  });
}
