import 'package:ascent/core/buddy/plan_pad.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 12, 17, 10);
  final today = DateTime(2026, 12, 12);
  DateTime at(int h, [int m = 0]) => DateTime(2026, 12, 12, h, m);

  test('a line is read like a note', () {
    expect(padLineFrom('gym 45m', now), const PadLine('Gym', minutes: 45));
    expect(
      padLineFrom('call mom at 7pm', now),
      const PadLine('Call mom', time: '19:00'),
    );
    expect(padLineFrom('   ', now), isNull);
    // A day is ignored: the pad has one day.
    expect(padLineFrom('read tomorrow', now)!.title, contains('Read'));
  });

  test('lines without a time follow the one before', () {
    const lines = [
      PadLine('Gym', minutes: 45),
      PadLine('Call mom', time: '19:00'),
      PadLine('DSA', minutes: 60),
      PadLine('Read'),
    ];
    expect(padTimes(lines, today, start: '17:30'), [
      at(17, 30),
      at(19),
      at(19, 30), // the call has no length: 30 min
      at(20, 30),
    ]);
    expect(padTimes(const [], today), isEmpty);
  });

  test('a fresh plan starts at the next half hour today, 9 on other days', () {
    expect(padStart(today, now), '17:30');
    expect(padStart(today, DateTime(2026, 12, 12, 17, 40)), '18:00');
    expect(padStart(DateTime(2026, 12, 13), now), '09:00');
  });

  test('the pad becomes a plan; a dragged line follows the one above', () {
    const lines = [PadLine('Gym', minutes: 45), PadLine('Read', time: '21:00')];
    final plan = padToPlan('', today, lines, start: '18:00');
    expect(plan['title'], 'Your plan');
    expect(plan['items'], [
      {
        'kind': 'todo',
        'title': 'Gym',
        'date': '2026-12-12',
        'time': '18:00',
        'minutes': 45,
      },
      {'kind': 'todo', 'title': 'Read', 'date': '2026-12-12', 'time': '21:00'},
    ]);
    expect(padMove(lines, 1, 0), const [
      PadLine('Read'),
      PadLine('Gym', minutes: 45),
    ]);
  });

  test('100 lines lay out without trouble', () {
    final many = [for (var i = 0; i < 100; i++) PadLine('Step $i', minutes: 5)];
    final times = padTimes(many, today, start: '06:00');
    expect(times.last, at(14, 15));
  });
}
