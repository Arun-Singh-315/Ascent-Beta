import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/features/today/models/things_day.dart';
import 'package:flutter_test/flutter_test.dart';

final _day = DateTime(2026, 12, 2);
final _now = DateTime(2026, 12, 2, 12, 0);

TodayActivityItem _thing(
  String title, {
  int? hour,
  bool done = false,
  bool overdue = false,
  String source = 'task',
  int? taskId,
  DateTime? planned,
}) => TodayActivityItem(
  id: 'task_${taskId ?? title.hashCode}',
  title: title,
  sourceType: source,
  status: done ? TodayActivityStatus.done : TodayActivityStatus.notStarted,
  elapsedSecondsToday: 0,
  categoryTag: 'Task',
  linkedTaskId: taskId ?? title.hashCode,
  plannedDate: planned ?? _day,
  scheduledTime: hour == null
      ? null
      : DateTime(_day.year, _day.month, _day.day, hour),
  isOverdue: overdue,
);

Reminder _reminder(int id, String title, int hour, {int? taskId}) => Reminder(
  id: id,
  title: title,
  linkedTaskId: taskId,
  scheduledAt: DateTime(_day.year, _day.month, _day.day, hour),
  alarmEnabled: true,
  alertSyncPending: false,
  isActive: true,
  createdAt: _day,
);

void main() {
  test('one list in time order with a Now line; any time after it', () {
    final view = buildThingsDay(
      day: _day,
      now: _now,
      items: [
        _thing('Gym', hour: 18),
        _thing('Stand-up', hour: 9, done: true),
        _thing('Call mom'),
      ],
      reminders: [_reminder(1, 'Pay bill', 15)],
    );
    final labels = [
      for (final e in view.timed)
        switch (e) {
          ThingEntry(:final item) => item.title,
          ReminderEntry(:final reminder) => reminder.title,
          NowEntry() => 'NOW',
          MedicineEntry() => 'MED',
        },
    ];
    expect(labels, ['Stand-up', 'NOW', 'Pay bill', 'Gym']);
    expect((view.anytime.single as ThingEntry).item.title, 'Call mom');
    expect(view.left, 2);
    expect(view.done, 1);
  });

  test('medicine at the same time folds into one line', () {
    final view = buildThingsDay(
      day: _day,
      now: _now,
      items: [
        _thing('Thyroid', hour: 8, source: 'medicine', done: true),
        _thing('Vitamin D', hour: 8, source: 'medicine'),
        _thing('Iron', hour: 21, source: 'medicine'),
      ],
      reminders: const [],
    );
    final meds = view.timed.whereType<MedicineEntry>().toList();
    expect(meds.length, 2);
    expect(meds.first.doses.length, 2);
    expect(meds.first.taken, 1);
  });

  test('a reminder for a to-do on the list is not shown twice', () {
    final view = buildThingsDay(
      day: _day,
      now: _now,
      items: [_thing('Gym', hour: 18, taskId: 7)],
      reminders: [_reminder(1, 'Gym', 18, taskId: 7)],
    );
    expect(view.timed.whereType<ReminderEntry>(), isEmpty);
  });

  test('overdue sits apart; other days have no Now line', () {
    final today = buildThingsDay(
      day: _day,
      now: _now,
      items: [_thing('Old errand', overdue: true)],
      reminders: const [],
    );
    expect(today.overdue.single.title, 'Old errand');
    expect(today.movableOverdueTaskIds, isNotEmpty);

    final other = buildThingsDay(
      day: _day.add(const Duration(days: 1)),
      now: _now,
      items: [_thing('Gym', hour: 18)],
      reminders: const [],
    );
    expect(other.timed.whereType<NowEntry>(), isEmpty);
  });

  test('search keeps only matches', () {
    final view = buildThingsDay(
      day: _day,
      now: _now,
      items: [_thing('Gym', hour: 18), _thing('Groceries', hour: 10)],
      reminders: const [],
      query: 'gym',
    );
    expect(view.timed.length, 1);
  });
}
