import 'package:ascent/core/planning/day_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final day = DateTime(2027, 1, 1);

  test('computes planned, free, merged overlaps, and overload accurately', () {
    final blocks = [
      BusyBlock(
        id: 'a',
        title: 'Focus block',
        start: DateTime(2027, 1, 1, 9, 0),
        end: DateTime(2027, 1, 1, 11, 0), // 120m
        kind: BusyKind.task,
      ),
      BusyBlock(
        id: 'b',
        title: 'Overlap dose',
        start: DateTime(2027, 1, 1, 10, 0),
        end: DateTime(2027, 1, 1, 10, 30), // fully inside block a
        kind: BusyKind.care,
      ),
      BusyBlock(
        id: 'c',
        title: 'Walk',
        start: DateTime(2027, 1, 1, 18, 0),
        end: DateTime(2027, 1, 1, 19, 0), // 60m
        kind: BusyKind.task,
      ),
    ];

    final analysis = DayScheduleAnalysis.build(
      day: day,
      now: DateTime(2027, 1, 1, 7, 0),
      blocks: blocks,
    );

    expect(analysis.plannedMinutes, 180);
    expect(analysis.availableMinutes, 15 * 60 + 30); // 7:00 -> 22:30 = 930m
    expect(analysis.freeMinutes, 930 - 180);
    expect(analysis.overloadedMinutes, 0);
  });

  test('detects conflicts and finds next free slot cleanly', () {
    final blocks = [
      BusyBlock(
        id: 't1',
        taskId: 1,
        title: 'Meeting',
        start: DateTime(2027, 1, 1, 14, 0),
        end: DateTime(2027, 1, 1, 15, 0),
        kind: BusyKind.task,
      ),
      BusyBlock(
        id: 'r1',
        title: 'Medicine',
        start: DateTime(2027, 1, 1, 15, 0),
        end: DateTime(2027, 1, 1, 15, 20),
        kind: BusyKind.care,
      ),
    ];
    final analysis = DayScheduleAnalysis.build(
      day: day,
      now: DateTime(2027, 1, 1, 13, 0),
      blocks: blocks,
    );

    final hits = analysis.conflictsWith(
      DateTime(2027, 1, 1, 14, 30),
      DateTime(2027, 1, 1, 15, 10),
    );
    expect(hits.length, 2);

    // Excluding task 1 leaves only the care block conflicting.
    final withoutSelf = analysis.conflictsWith(
      DateTime(2027, 1, 1, 14, 15),
      DateTime(2027, 1, 1, 14, 45),
      excludeTaskId: 1,
    );
    expect(withoutSelf, isEmpty);

    // Next free 45m slot jumps past 15:20 rounded up to 15:30!
    final slot = analysis.nextFreeSlot(45, after: DateTime(2027, 1, 1, 14, 0));
    expect(slot, DateTime(2027, 1, 1, 15, 30));
  });

  test('freeGaps lists intervals >= minGapMinutes', () {
    final analysis = DayScheduleAnalysis.build(
      day: day,
      now: DateTime(2027, 1, 1, 9, 0),
      blocks: [
        BusyBlock(
          id: '1',
          title: 'Block 1',
          start: DateTime(2027, 1, 1, 9, 10),
          end: DateTime(2027, 1, 1, 10, 0),
          kind: BusyKind.task,
        ),
        BusyBlock(
          id: '2',
          title: 'Block 2',
          start: DateTime(2027, 1, 1, 11, 0),
          end: DateTime(2027, 1, 1, 12, 0),
          kind: BusyKind.task,
        ),
      ],
    );
    final gaps = analysis.freeGaps(minGapMinutes: 30);
    expect(gaps.first.start, DateTime(2027, 1, 1, 10, 0));
    expect(gaps.first.minutes, 60);
    expect(gaps.last.start, DateTime(2027, 1, 1, 12, 0));
  });

  test('formatMinutesShort formats cleanly', () {
    expect(formatMinutesShort(0), '0m');
    expect(formatMinutesShort(45), '45m');
    expect(formatMinutesShort(120), '2h');
    expect(formatMinutesShort(135), '2h 15m');
  });
}
