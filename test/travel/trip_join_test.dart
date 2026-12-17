import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/trip_checks.dart';
import 'package:ascent/core/travel/trip_join.dart';
import 'package:ascent/core/travel/trip_plan_service.dart';
import 'package:ascent/core/travel/trip_ready.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'trip_fixtures.dart';

void main() {
  late AppDatabase db;
  late TripPlanService plans;
  late TripCheckService checks;
  late TripJoin joins;
  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    plans = TripPlanService(db);
    checks = TripCheckService(db);
    joins = TripJoin(db);
  });
  tearDown(() => db.close());

  DateTime day(int n) {
    final d = DateTime.now();
    return DateTime(d.year, d.month, d.day + n);
  }

  Future<String> make(int inDays, List<String> people) async {
    final f = await FakeScout()
        .scout(amarkantak, from: jabalpur, start: day(inDays), days: 3)
        .last;
    return plans.save(
      to: amarkantak,
      from: jabalpur,
      start: day(inDays),
      days: 3,
      facts: f,
      people: people,
    );
  }

  Future<String> dump() async {
    final out = StringBuffer();
    for (final t in const [
      'trips', 'trip_people', 'trip_expenses', 'trip_expense_shares', //
      'trip_bookings', 'trip_stops', 'trip_checks', 'trip_plans', 'reminders',
    ]) {
      final rows = await db.customSelect('SELECT * FROM $t ORDER BY id').get();
      out.writeln(
        '$t ${rows.map((r) => {...r.data}..remove('alert_sync_pending')).toList()}',
      );
    }
    return '$out';
  }

  test('two trips become one, and Undo puts both back exactly', () async {
    final a = await make(5, ['Ravi']);
    final b = await make(9, ['ravi', 'Neha']);
    await plans.travel.editTrip(b, name: 'Hampi');
    final ravi = (await plans.travel.trip(
      b,
    ))!.people.firstWhere((p) => p.name.toLowerCase() == 'ravi');
    final everyone = (await plans.travel.trip(b))!.people;
    await plans.travel.addBill(
      tripId: b,
      title: 'Dinner',
      amount: 900,
      paidBy: ravi.id,
      sharedWith: [for (final p in everyone) p.id],
    );
    await plans.bookings.save(
      TicketDraft(
        kind: BookingKind.train,
        title: 'Train home',
        from: 'Pendra Road',
        to: 'Jabalpur',
        start: day(11).add(const Duration(hours: 9)),
        startTimed: true,
      ),
      tripId: b,
    );
    for (final id in [a, b]) {
      await checks.ensure(id);
      await checks.setReminders(id);
    }
    await checks.add(b, CheckPhase.bags, 'binoculars');
    final ringAt = day(8).add(const Duration(hours: 9));
    await checks.remindMe(b, 'call the guide', ringAt);
    final before = await dump();

    final r = await joins.join(b, a);
    expect(r.id, a, reason: 'the earlier one stays');
    expect(r.name, 'Amarkantak and Hampi');
    final t = (await plans.travel.trip(a))!;
    expect(await plans.travel.trip(b), isNull);
    expect((t.trip.startDay, t.trip.endDay), (day(5), day(11)));
    expect(t.people.map((p) => p.name), ['You', 'Ravi', 'Neha']);
    // Ravi is one person now, with his bill and his share.
    final one = t.people.firstWhere((p) => p.name == 'Ravi');
    expect(t.expenses.single.paidBy, one.id);
    expect(
      t.shares.map((s) => s.personId).toSet(),
      t.people.map((p) => p.id).toSet(),
    );
    expect(await plans.bookings.bookings(tripId: a), hasLength(1));
    await checks.ensure(a);
    expect(
      (await checks.checks(a)).where((c) => c.title == 'Binoculars'),
      hasLength(1),
    );
    final rings = await checks.watchReminders(a).first;
    expect(
      rings.where((x) => x.title == 'Call the guide').single.at,
      ringAt,
      reason: 'joining does not move it',
    );
    expect(rings.where((x) => x.title.contains('milk')), hasLength(1));

    await r.undo();
    expect(await dump(), before);
  });
}
