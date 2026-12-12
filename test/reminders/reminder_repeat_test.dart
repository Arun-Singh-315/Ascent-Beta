import 'package:ascent/core/reminders/reminder_repeat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final at = DateTime(2026, 12, 10, 9, 30); // Thursday the 10th

  test('rules read back, and say themselves in words', () {
    expect(repeatName('daily'), 'Every day');
    expect(repeatName('weekdays'), 'Weekdays');
    expect(repeatName('weekly:3'), 'Every Wednesday');
    expect(repeatName('monthly:10'), 'Monthly on the 10th');
    expect(repeatName('monthly:1'), 'Monthly on the 1st');
    expect(repeatName('every:3'), 'Every 3 days');
    expect(repeatName(null), isNull);
    expect(repeatName('monthly:40'), isNull);
    expect(ruleFor(RepeatKind.weekly, at), 'weekly:4');
    expect(ruleFor(RepeatKind.monthly, at), 'monthly:10');
  });

  test('the next time keeps the time of day', () {
    expect(nextRepeat('daily', at, at), DateTime(2026, 12, 11, 9, 30));
    // Friday 11th done: weekdays skip to Monday.
    expect(
      nextRepeat('weekdays', at, DateTime(2026, 12, 11, 10)),
      DateTime(2026, 12, 14, 9, 30),
    );
    expect(nextRepeat('weekly:4', at, at), DateTime(2026, 12, 17, 9, 30));
    expect(nextRepeat('every:3', at, at), DateTime(2026, 12, 13, 9, 30));
    expect(nextRepeat(null, at, at), isNull);
  });

  test('monthly on the 10th, like a SIP; a short month uses its last day', () {
    expect(nextRepeat('monthly:10', at, at), DateTime(2027, 1, 10, 9, 30));
    final end = DateTime(2027, 1, 31, 8);
    expect(nextRepeat('monthly:31', end, end), DateTime(2027, 2, 28, 8));
  });

  test('a reminder missed for days catches up to the next one ahead', () {
    final later = DateTime(2026, 12, 20, 12);
    expect(nextRepeat('daily', at, later), DateTime(2026, 12, 21, 9, 30));
    expect(nextRepeat('monthly:10', at, later), DateTime(2027, 1, 10, 9, 30));
  });
}
