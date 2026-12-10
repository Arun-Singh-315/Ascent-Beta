import 'package:ascent/core/buddy/buddy_check_ins.dart';
import 'package:ascent/core/buddy/buddy_pulse.dart';
import 'package:ascent/core/buddy/day_alarms.dart';
import 'package:ascent/core/buddy/day_state.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// A day far from the real one, so rows' real creation time isn't "today".
DateTime at(int h, [int m = 0, int d = 9]) => DateTime(2030, 1, d, h, m);

PulseTask task(int id, String title, int h, {bool done = false}) =>
    PulseTask(id: id, title: title, at: at(h), done: done);

void main() {
  group('noticing a slipped day', () {
    final day = [
      task(1, 'Wake up', 7),
      task(2, 'Gym', 8),
      task(3, 'DSA', 10),
      task(4, 'Read', 18),
    ];

    test('two in a row with nothing done yet, after a grace', () {
      expect(slipMoment(day, null), at(8, 15));
      expect(daySlip(day, null, at(8, 10)), isNull);
      final slip = daySlip(day, null, at(10, 20))!;
      expect(slip.missed.map((t) => t.id), [1, 2, 3]);
      expect(slip.line, '“Wake up” and 2 more went by.');
    });

    test('once they have been seen it takes three', () {
      expect(slipMoment(day, at(7, 30)), at(18, 15));
      expect(slipMoment(day, at(9)), isNull);
      expect(slipMoment(const [], null), isNull);
    });

    test('plan alarms stop at that moment, until midnight', () {
      final p = DayPicture(day: at(0), tasks: day);
      expect(p.holds(at(7, 50)), isFalse);
      expect(p.holds(at(9, 50)), isTrue);
      expect(p.holds(at(0, 0, 10)), isFalse);
      final n = dayCheckNotice(p, at(6))!;
      expect(n.at, at(8, 15));
      expect(n.body, contains('“Wake up” and 1 more went by.'));
      expect(
        dayCheckNotice(p, at(6), redact: true)!.body,
        isNot(contains('Wake up')),
      );
      // Already asked: Home takes it from there.
      expect(dayCheckNotice(p, at(9)), isNull);
    });
  });

  test('understands how they feel, not errands or other people', () {
    expect(feelingIn('I’m down with fever'), DayKind.fever);
    expect(feelingIn('fever'), DayKind.fever);
    expect(feelingIn('not feeling well today'), DayKind.unwell);
    expect(feelingIn('so tired today'), DayKind.tired);
    expect(feelingIn('taking the day off'), DayKind.off);
    for (final other in [
      'buy fever medicine',
      'mom has fever',
      'call doctor about fever at 6',
      'I had fever yesterday',
      'do I have fever?',
      'read about the flu pandemic',
      'call mom at 6',
    ]) {
      expect(feelingIn(other), isNull, reason: other);
    }
  });

  group('answering', () {
    late AppDatabase db;
    late DateTime now;
    late DayStates days;
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      now = at(10, 20);
      days = DayStates(db, clock: () => now);
    });
    tearDown(() => db.close());

    Future<int> add(String title, DateTime when, {String? priority}) =>
        db.taskDao.insertTask(
          TaskTableCompanion.insert(
            title: title,
            plannedDate: Value(when),
            priority: priority == null ? const Value.absent() : Value(priority),
          ),
        );
    Future<DateTime?> when(int id) async =>
        (await db.taskDao.getTaskById(id))!.plannedDate;

    test('a rest day moves what is open, is remembered, and Undo', () async {
      final gym = await add('Gym', at(8));
      final read = await add('Read', at(18));
      final row = await days.takeOff(DayKind.fever);
      expect(await when(gym), at(8, 0, 10));
      expect(await when(read), at(18, 0, 10));
      expect(row.movedTasks, {gym: at(8), read: at(18)});
      final p = await days.picture(now);
      expect(p.resting, isTrue);
      expect(p.slip(now), isNull);
      expect(p.holds(at(18)), isTrue);
      expect((await days.watchRestDays().first).single.what, DayKind.fever);
      // The next morning asks how they are.
      final next = await days.picture(at(9, 0, 10));
      expect(next.askBetter(at(9, 0, 10)), isTrue);

      await days.remove(row);
      expect(await when(gym), at(8));
      expect(await days.forDay(now), isNull);
    });

    test('feeling better replans from now and keeps the record', () async {
      final gym = await add('Gym', at(8));
      final read = await add('Read', at(18));
      await days.takeOff(DayKind.fever);
      now = at(15);
      final plan = await days.feelBetter();
      expect(await when(gym), at(15, 15));
      expect(await when(read), at(18));
      expect(plan.note, 'Moved 1 thing, first at 3:15 pm');
      final row = (await days.watchRestDays().first).single;
      expect(row.resting, isFalse);
      expect(row.endedAt, at(15));
    });

    test('replan fits missed things in; waking up is just ticked', () async {
      final wake = await add('Wake up', at(7));
      final gym = await add('Gym', at(8));
      final dsa = await add('DSA', at(11));
      expect((await days.picture(now)).slip(now), isNotNull);
      final plan = await days.replan();
      expect(
        (await db.taskDao.getTaskById(wake))!.actualCompletedDate,
        isNotNull,
      );
      expect(await when(dsa), at(11));
      expect((await when(gym))!.isAfter(now), isTrue);
      expect((await days.picture(now)).slip(now), isNull);
      await plan.undo();
      expect(await when(gym), at(8));
      expect(await days.forDay(now), isNull);
      expect((await days.picture(now)).slip(now), isNotNull);
    });

    test('"I’m on it" keeps the plan and lets alarms ring', () async {
      final gym = await add('Gym', at(8));
      await add('DSA', at(9));
      await add('Read', at(18));
      await days.answer();
      expect(await when(gym), at(8));
      final p = await days.picture(now);
      expect(p.slip(now), isNull);
      expect(p.holds(at(18)), isFalse);
      expect(await days.watchRestDays().first, isEmpty);
    });

    test('the notification buttons answer too', () async {
      final gym = await add('Gym', at(8));
      expect(
        await applyDayAction(db, dayActionUnwell, clock: () => now),
        startsWith('Get well soon. 1 thing moved to tomorrow.'),
      );
      expect(await when(gym), at(8, 0, 10));
    });

    test('only plan reminders go quiet; important and own ones ring', () async {
      Future<int> remind(String title, DateTime t, [int? taskId]) =>
          db.reminderDao.insertReminder(
            ReminderTableCompanion.insert(
              title: title,
              scheduledAt: t,
              linkedTaskId: Value(taskId),
            ),
          );
      await add('Wake up', at(7));
      await add('Gym', at(8));
      final read = await remind('Read', at(18), await add('Read', at(18)));
      await remind(
        'Flight',
        at(19),
        await add('Flight', at(19), priority: 'high'),
      );
      await remind('Pay rent', at(20));
      final hold = await remindersToHold(db, [await days.picture(now)], now);
      expect(hold, {read});
    });
  });

  test('the morning after a sick day asks first', () {
    final n = morningNotice(at(0), const [], at(6), afterSick: true)!;
    expect(n.title, 'Feeling better today?');
  });
}
