import 'package:ascent/core/promises/promise_service.dart';
import 'package:ascent/features/promises/promise_copy.dart';
import 'package:flutter_test/flutter_test.dart';

PromiseProgress _p({int streak = 0, int? length = 21, int days = 21}) =>
    PromiseProgress(
      dayNumber: 3,
      length: length,
      kept: 2,
      missed: 0,
      graceAllowance: 3,
      graceUsed: 0,
      streak: streak,
      best: streak,
      today: null,
      yesterdayOpen: false,
      finished: false,
      days: [
        DayMark.kept,
        DayMark.kept,
        DayMark.open,
        for (var i = 3; i < days; i++) DayMark.future,
      ],
    );

void main() {
  test('next milestone and how many kept days it needs', () {
    expect(nextMilestone(_p(streak: 4)), (7, 3));
    expect(
      promiseMilestoneLine(_p(streak: 6)),
      '1 more kept day for a 7-day streak',
    );
    expect(nextMilestone(_p(streak: 21)), isNull);
    // A 7-day run never promises a 14-day streak.
    expect(nextMilestone(_p(streak: 7, length: 7, days: 7)), isNull);
  });

  test('the run sits in Monday-first weeks with today marked', () {
    // Wednesday 25 Nov 2026 start; today Friday 27.
    final weeks = promiseWeeks(
      DateTime(2026, 11, 25),
      _p(),
      DateTime(2026, 11, 27),
    );
    expect(weeks.first.first.day.weekday, DateTime.monday);
    expect(weeks.every((w) => w.length == 7), isTrue);
    final cells = weeks.expand((w) => w).toList();
    expect(
      cells.firstWhere((c) => c.day == DateTime(2026, 11, 24)).mark,
      isNull,
    );
    expect(
      cells.firstWhere((c) => c.day == DateTime(2026, 11, 25)).mark,
      DayMark.kept,
    );
    expect(cells.where((c) => c.isToday).single.day, DateTime(2026, 11, 27));
    // 21 days from the 25th end on 15 Dec: four Monday-first weeks.
    expect(weeks.length, 4);
  });

  test('recent days keep only the last weeks up to today', () {
    final weeks = promiseWeeks(
      DateTime(2026, 11, 1),
      _p(days: 30, length: 30),
      DateTime(2026, 11, 27),
      recentDays: 7,
    );
    expect(weeks.length, lessThanOrEqualTo(2));
    expect(weeks.last.any((c) => c.isToday), isTrue);
  });
}
