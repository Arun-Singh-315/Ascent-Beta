import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/promises/promise_service.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/travel_split.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TravelService travel;
  final now = DateTime(2026, 11, 29, 14);

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    travel = TravelService(db, clock: () => now);
  });
  tearDown(() => db.close());

  Future<TripView> goa() async {
    final id = await travel.createTrip(
      name: 'Goa',
      start: now.subtract(const Duration(days: 1)),
      end: now.add(const Duration(days: 2)),
      me: const PersonDraft('You', diet: Diet.nonveg, drinks: true),
      party: const [
        PersonDraft('Asha', diet: Diet.veg),
        PersonDraft('Ravi', diet: Diet.nonveg, drinks: true),
      ],
      budget: 30000,
    );
    return (await travel.trip(id))!;
  }

  test('a trip keeps diets, drinks and its budget', () async {
    final t = await goa();
    expect(t.trip.budget, 30000);
    expect(t.people.map((p) => p.diet), ['nonveg', 'veg', 'nonveg']);
    expect(t.people.map((p) => p.drinks), [true, false, true]);
    expect(t.nights, 3);
  });

  test('a food bill splits by diet on its own', () async {
    final t = await goa();
    await travel.addBill(
      tripId: t.id,
      title: 'Shack lunch',
      amount: 1500,
      vegPart: 600,
    );
    final v = (await travel.trip(t.id))!;
    final bill = v.expenses.single;
    expect(bill.category, 'food');
    expect(bill.splitMode, 'diet');
    final asha = v.people[1].id;
    expect(v.shareOf(asha), 200); // only the veg part, 600 / 3
    expect(v.shareOf(v.me!.id), 650); // 200 + 900 / 2
  });

  test('a bill at a place is shared by the people who were there', () async {
    final t = await goa();
    final visit = await travel.addVisit(name: 'Tito’s', tripId: Value(t.id));
    await travel.setVisitPeople(visit, [t.me!.id, t.people[2].id]);
    await travel.addBill(
      tripId: t.id,
      visitId: visit,
      title: 'Beers',
      amount: 800,
    );
    final v = (await travel.trip(t.id))!;
    expect(v.peopleAt(visit).length, 2);
    expect(v.shareOf(t.people[1].id), 0);
    expect(v.shareOf(t.people[2].id), 400);
  });

  test('ending a trip makes it not live', () async {
    final t = await goa();
    expect(t.isLive(now), isTrue);
    await travel.endTrip(t.id);
    final v = (await travel.trip(t.id))!;
    expect(v.ended, isTrue);
    expect(v.isLive(now), isFalse);
  });

  test('an instant place gets its name when the phone knows it', () async {
    final id = await travel.addVisit(name: 'New place', named: false);
    await travel.nameVisit(
      id,
      fix: const LocationFix(15.5, 73.7),
      guesses: const [PlaceGuess('Thalassa', area: 'Vagator', kind: 'food')],
      weather: '27°, clear',
    );
    final v = (await travel.visit(id))!;
    expect(v.name, 'Thalassa');
    expect(v.kind, 'food');
    expect(v.weather, '27°, clear');
    // A name the user typed is never overwritten.
    await travel.editVisit(id, name: 'Our spot');
    await travel.nameVisit(
      id,
      fix: null,
      guesses: const [PlaceGuess('Elsewhere')],
    );
    expect((await travel.visit(id))!.name, 'Our spot');
  });

  test('many trips load together', () async {
    for (var i = 0; i < 30; i++) {
      final id = await travel.createTrip(name: 'Trip $i', people: ['A', 'B']);
      await travel.addBill(tripId: id, title: 'Cab', amount: 300);
    }
    final all = await travel.trips();
    expect(all.length, 30);
    expect(all.every((t) => t.people.length == 3), isTrue);
    expect(all.every((t) => t.shares.length == 3), isTrue);
  });

  test(
    'Travel changes fire even when Promises and Water watch first',
    () async {
      // Drift shares streams by SQL text; identical change queries used to
      // merge, so Travel missed its own writes once Promises was on screen.
      final promises = PromiseService(
        db,
        clock: () => now,
      ).watchAll().listen((_) {});
      final water = db.waterDao.watchPast7DaysHistory().listen((_) {});
      var ticks = 0;
      final sub = travel.changes().listen((_) => ticks++);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final before = ticks;
      await travel.addVisit(name: 'Cafe Mondegar');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(ticks, greaterThan(before));
      await sub.cancel();
      await promises.cancel();
      await water.cancel();
    },
  );
}
