import 'package:ascent/core/services/quick_capture_service.dart';
import 'package:ascent/features/buddy/buddy_quick_add.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 12, 20); // Saturday the 12th
  CaptureDraft line(String t) => parseCaptureLine(t, now, 0);

  test('a monthly SIP typed anywhere becomes one repeating reminder', () {
    final d = line('pay SIP every 10th');
    expect(d.kind, CaptureKind.reminder);
    expect(d.repeat, 'monthly:10');
    expect(d.title, 'Pay SIP');
    expect(d.at, DateTime(2027, 1, 10, 10));
  });

  test('a weekly one keeps its time', () {
    final d = line('call mom every sunday at 7pm');
    expect((d.kind, d.repeat), (CaptureKind.reminder, 'weekly:7'));
    expect(d.at, DateTime(2026, 12, 13, 19));
    expect(d.title.toLowerCase(), contains('call mom'));
  });

  test('"remind me daily" repeats; a plain daily habit stays a routine', () {
    final r = line('remind me daily to stretch at 8am');
    expect((r.kind, r.repeat), (CaptureKind.reminder, 'daily'));
    expect(r.at, DateTime(2026, 12, 13, 8));
    expect(line('gym daily').kind, CaptureKind.routine);
    expect(line('buy milk').repeat, isNull);
    expect(line('idea: every 10th a review').kind, CaptureKind.thought);
  });

  test('the repeat survives a round trip', () {
    final d = line('rent on the 1st of every month');
    expect(CaptureDraft.fromJson(d.toJson()).repeat, 'monthly:1');
  });

  test('Things and Mind send a line on only when it belongs elsewhere', () {
    CaptureKind? things(String t) =>
        capturedElsewhere(t, CaptureKind.todo, now: now);
    CaptureKind? mind(String t) =>
        capturedElsewhere(t, CaptureKind.thought, now: now);
    expect(things('spent 250 on lunch'), CaptureKind.expense);
    expect(things('water 500'), CaptureKind.water);
    expect(things('idea: a podcast about cities'), CaptureKind.thought);
    expect(things('pay SIP every 10th'), CaptureKind.reminder);
    expect(things('call mom at 6'), isNull);
    expect(things('gym 45m'), isNull);
    expect(mind('todo: buy milk'), CaptureKind.todo);
    expect(mind('remind me to call the bank at 5pm'), CaptureKind.reminder);
    expect(mind('spent 250 on lunch'), CaptureKind.expense);
    // A thought that merely mentions things stays a thought.
    expect(mind('maybe I should call mom more often'), isNull);
    expect(mind('the water at the lake was so calm'), isNull);
  });
}
