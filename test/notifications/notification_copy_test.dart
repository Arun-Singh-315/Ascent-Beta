import 'package:ascent/core/notifications/day_brief.dart';
import 'package:ascent/core/notifications/notification_copy.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/features/settings/widgets/notification_samples.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final at = DateTime(2026, 12, 15, 18);
  NotificationCopy one(NotifyKind kind, NotifyItem item) =>
      notificationCopyFor(kind, [item]);

  test('every kind is short facts: no emoji, no "Tap to", 40 characters', () {
    final long = 'Prepare the quarterly architecture review document ' * 3;
    final all = [
      ...NotificationSamples.copies,
      for (final k in NotifyKind.values) ...[
        // A brief always has a line under its title.
        if (k != NotifyKind.brief)
          one(k, NotifyItem(long, detail: '1 tablet', note: 'A note', at: at)),
        if (const {
          NotifyKind.dose,
          NotifyKind.doseAgain,
          NotifyKind.planStep,
          NotifyKind.followUp,
          NotifyKind.brief,
          NotifyKind.wrap,
        }.contains(k))
          notificationCopyFor(k, [
            for (var i = 0; i < 7; i++) NotifyItem('$long$i', at: at),
          ]),
      ],
    ];
    // The samples in Design Lab show every kind there is.
    expect(NotificationSamples.copies, hasLength(NotifyKind.values.length));
    for (final c in all) {
      expect(c.title.runes.length, lessThanOrEqualTo(40), reason: c.title);
      expect(c.lines, isNotEmpty);
      expect(c.lines.every((l) => l.trim().isNotEmpty), isTrue, reason: '$c');
      for (final text in [c.title, c.body, c.summary]) {
        expect(text, isNot(contains('Tap')));
        expect(text.runes.any((r) => r > 0x2100), isFalse, reason: text);
      }
    }
  });

  test('the words of each alert', () {
    final call = one(NotifyKind.reminder, NotifyItem('Call mom', at: at));
    expect((call.title, call.body), ('Call mom · 6:00 pm', 'It’s time'));
    // A long one keeps its time, and all of its words below.
    final long = one(
      NotifyKind.reminder,
      NotifyItem('Send the signed rental agreement to the owner', at: at),
    );
    expect(long.title, endsWith('… · 6:00 pm'));
    expect(long.body, 'Send the signed rental agreement to the owner');
    final dose = one(
      NotifyKind.dose,
      NotifyItem('Iron', detail: '1 tablet', note: 'After food', at: at),
    );
    expect(
      (dose.title, dose.body, dose.summary),
      ('Time for Iron, 1 tablet', 'After food · due 6:00 pm', 'Care · 6:00 pm'),
    );
  });

  test('app lock hides what it is about', () {
    for (final k in [
      NotifyKind.planStep,
      NotifyKind.recap,
      NotifyKind.dayCheck,
      NotifyKind.followUp,
      NotifyKind.wrap,
    ]) {
      for (final n in [1, 2]) {
        final c = notificationCopyFor(k, [
          for (var i = 0; i < n; i++) NotifyItem('Secret', at: at),
        ], redact: true);
        expect('${c.title}${c.body}', isNot(contains('Secret')), reason: '$k');
      }
    }
  });

  test('bills are money, errands are not', () {
    expect(isMoneyTitle('Anthropic · ₹2,399'), isTrue);
    expect(isMoneyTitle('Pay rent'), isTrue);
    expect(isMoneyTitle('Call mom'), isFalse);
    expect(isMoneyTitle('Homework due'), isFalse);
  });

  group('the day in two silent notes', () {
    final day = DateTime(2026, 12, 15);
    final now = DateTime(2026, 12, 15, 6);
    Task task(String title, DateTime planned) => Task(
      id: title.hashCode,
      title: title,
      plannedDate: planned,
      isArchived: false,
      isDailyStanding: false,
      priority: 'medium',
      revisitFlag: false,
      createdAt: now,
      updatedAt: now,
    );
    final tasks = [
      task('Gym', DateTime(2026, 12, 15, 18)),
      task('DSA', DateTime(2026, 12, 15, 9, 30)),
      task('Groceries', day),
      task('Old', DateTime(2026, 12, 13)),
      task('Tomorrow', DateTime(2026, 12, 16)),
    ];

    test('the morning brief says what is on', () {
      final n = morningBrief(
        day,
        now: now,
        tasks: tasks,
        doses: {DateTime(2026, 12, 15, 8), DateTime(2026, 12, 15, 20)},
      )!;
      expect(n.at, DateTime(2026, 12, 15, 8));
      expect(n.copy.title, 'Tuesday at a glance');
      expect(n.copy.lines, [
        '3 things · first at 9:30 am',
        '2 medicine times',
        '1 still open from before',
      ]);
      expect(morningBrief(day, now: DateTime(2026, 12, 15, 9)), isNull);
      expect(morningBrief(day, now: now)!.copy.body, 'Nothing planned yet');
      expect(
        morningBrief(day, now: now, afterSick: true)!.copy.title,
        'Feeling better today?',
      );
    });

    test('the evening wrap lists what is open, or stays away', () {
      final n = eveningWrap(day, now: now, tasks: tasks)!;
      expect(n.copy.title, '4 things still open');
      expect(n.copy.lines.first, 'Gym');
      expect(eveningWrap(day, now: now), isNull);
    });
  });
}
