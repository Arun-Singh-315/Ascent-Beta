import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/home/model/day_summary.dart';
import 'package:ascent/features/home/model/home_day.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime _at(int h, [int m = 0]) => DateTime(2026, 11, 28, h, m);

TodayActivityItem _item(String id, {bool done = false, bool overdue = false}) =>
    TodayActivityItem(
      id: id,
      title: id,
      sourceType: 'task',
      status: done ? TodayActivityStatus.done : TodayActivityStatus.notStarted,
      elapsedSecondsToday: 0,
      categoryTag: 'general',
      isOverdue: overdue,
      plannedDate: _at(0),
    );

HomeDay _day(
  DateTime now, {
  int done = 0,
  int open = 0,
  int overdue = 0,
  int water = 0,
  int focus = 0,
  bool live = false,
}) => buildHomeDay(
  now: now,
  activities: [
    for (var i = 0; i < done; i++) _item('d$i', done: true),
    for (var i = 0; i < open; i++) _item('o$i'),
    for (var i = 0; i < overdue; i++) _item('x$i', overdue: true),
  ],
  reminders: const [],
  hasLiveSession: live,
  waterMl: water,
  waterGoalMl: 2500,
  focusMinutes: focus,
  focusGoalMinutes: 60,
);

void main() {
  test('percent and values', () {
    final s = buildDaySummary(
      _day(_at(10), done: 5, open: 3, water: 1800, focus: 45),
    );
    expect(s.percent, 63);
    expect(s.lines[0].value, '5');
    expect(s.lines[0].unit, '/8');
    expect(s.lines[1].value, '1.8');
    expect(s.lines[1].unit, ' L');
    expect(s.lines[2].value, '45');
    expect(s.lines[0].progress, closeTo(5 / 8, .001));
  });

  test('no plan means no percent; empty values show a dash, never 0', () {
    final s = buildDaySummary(_day(_at(9)));
    expect(s.percent, isNull);
    for (final l in s.lines) {
      expect(l.value, '–');
      expect(l.unit, isEmpty);
      expect(l.progress, 0);
    }
  });
}
