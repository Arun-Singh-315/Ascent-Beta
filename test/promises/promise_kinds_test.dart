import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/promises/promise_service.dart';
import 'package:ascent/features/promises/promise_copy.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late PromiseService service;
  var now = DateTime(2026, 11, 2, 20); // a Monday

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    service = PromiseService(db, clock: () => now);
  });
  tearDown(() => db.close());

  test('weekly: days done count toward the week; rest days are fine', () async {
    now = DateTime(2026, 11, 2, 20);
    final id = await service.create(
      title: 'Gym',
      kind: PromiseKind.weekly,
      target: 3,
      lengthDays: 21,
    );
    for (final d in [0, 2, 4]) {
      now = DateTime(2026, 11, 2 + d, 20);
      await service.checkIn(id, 'kept');
    }
    now = DateTime(2026, 11, 8, 20);
    final v = (await service.get(id))!;
    expect(v.progress.weekly, isTrue);
    expect(v.progress.weekDone, 3);
    expect(v.progress.streak, 1);
    expect(v.progress.missed, 0);
    expect(v.progress.days.where((d) => d == DayMark.rest), isNotEmpty);
    expect(v.progress.days.contains(DayMark.missed), isFalse);
  });

  test('grace per week: none means a miss breaks the streak', () async {
    now = DateTime(2026, 11, 2, 20);
    final id = await service.create(title: 'Walk', gracePerWeek: 0);
    await service.checkIn(id, 'kept');
    now = DateTime(2026, 11, 3, 20);
    await service.checkIn(id, 'missed', reason: 'Tired');
    final v = (await service.get(id))!;
    expect(v.progress.graceAllowance, 0);
    expect(v.progress.streak, 0);
    expect(v.checkIns.last.reason, 'Tired');
  });

  test('kinds keep their own words, and renew keeps the kind', () async {
    expect(promiseKindCopy(PromiseKind.avoid).kept, 'Stayed clean');
    expect(promiseKindCopy(PromiseKind.byTime).missed, 'Late');
    final id = await service.create(
      title: 'Sleep by 11',
      kind: PromiseKind.byTime,
    );
    final again = await service.renew(id);
    expect((await service.get(again))!.kind, PromiseKind.byTime);
  });

  test('insight: the weekday and reason misses cluster on', () async {
    now = DateTime(2026, 11, 7, 21); // Saturday
    final id = await service.create(title: 'Read', lengthDays: null);
    final rows = [
      for (final (d, r) in [
        (DateTime(2026, 11, 7), 'Busy'),
        (DateTime(2026, 11, 14), 'Busy'),
        (DateTime(2026, 11, 10), 'Tired'),
      ])
        PromiseCheckInRow(
          id: '$d',
          promiseId: id,
          day: d,
          result: 'missed',
          reason: r,
          createdAt: d,
          updatedAt: d,
        ),
    ];
    final v = (await service.get(id))!;
    final view = PromiseView(v.promise, rows, v.progress);
    expect(promiseInsight(view), 'You miss most on Saturdays · mostly Busy');
  });

  test('packs hold real templates of every kind', () {
    final all = promisePacks.values.expand((x) => x).toList();
    expect(all.length, greaterThanOrEqualTo(10));
    expect(
      all.any((p) => p.kind == PromiseKind.weekly && p.target != null),
      isTrue,
    );
    expect(all.any((p) => p.kind == PromiseKind.avoid), isTrue);
  });
}
