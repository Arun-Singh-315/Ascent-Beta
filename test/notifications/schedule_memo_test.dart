import 'package:ascent/core/notifications/schedule_memo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an alert set the same way twice is set once', () {
    final m = ScheduleMemo();
    expect(m.needsSchedule(1, 'a'), isTrue);
    m.scheduled(1, 'a');
    expect(m.needsSchedule(1, 'a'), isFalse);
    expect(m.needsSchedule(1, 'b'), isTrue, reason: 'it changed');
  });

  test('a cancel already done is not repeated', () {
    final m = ScheduleMemo();
    expect(m.needsCancel(1), isTrue, reason: 'unknown at start');
    m.cancelled(1);
    expect(m.needsCancel(1), isFalse);
    m.scheduled(1, 'a');
    expect(m.needsCancel(1), isTrue);
  });

  test('in a batch, cancels wait and are dropped for ids set again', () {
    final m = ScheduleMemo()..beginBatch();
    for (final id in [1, 2, 3]) {
      expect(m.defer(id), isTrue);
    }
    m.filling(2);
    expect(m.endBatch(), unorderedEquals([1, 3]));
    expect(m.defer(4), isFalse, reason: 'outside a batch it goes now');
  });

  test('nested batches settle only when the outer one ends', () {
    final m = ScheduleMemo()
      ..beginBatch()
      ..beginBatch();
    m.defer(7);
    expect(m.endBatch(), isEmpty);
    expect(m.endBatch(), [7]);
  });

  test('forget and clear make the next call go through', () {
    final m = ScheduleMemo()
      ..scheduled(1, 'a')
      ..cancelled(2);
    m.forget(1);
    expect(m.needsSchedule(1, 'a'), isTrue);
    m.clear();
    expect(m.needsCancel(2), isTrue);
  });
}
