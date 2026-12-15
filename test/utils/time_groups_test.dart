import 'package:ascent/core/utils/time_groups.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('today, yesterday, last 7 days, then months', () {
    final now = DateTime(2026, 12, 15, 10);
    final g = groupByTime(
      [
        DateTime(2025, 12, 1),
        DateTime(2026, 12, 15, 0, 1),
        DateTime(2026, 12, 14, 23, 59),
        DateTime(2026, 12, 9),
        DateTime(2026, 12, 8, 23),
        DateTime(2026, 11, 2),
        DateTime(2026, 12, 15, 9),
        DateTime(2026, 12, 20),
      ],
      (d) => d,
      now,
    );
    expect(g.map((x) => '${x.title} ${x.items.length}'), [
      'Coming up 1',
      'Today 2',
      'Yesterday 1',
      'Last 7 days 1',
      'December 1',
      'November 1',
      'December 2025 1',
    ]);
    expect(g[1].items.first.hour, 9, reason: 'newest first');
    expect(groupByTime(const <DateTime>[], (d) => d, now), isEmpty);
  });
}
