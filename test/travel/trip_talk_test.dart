import 'package:ascent/core/buddy/claude_client.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/day_planner.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/trip_facts.dart';
import 'package:ascent/core/travel/trip_plan_service.dart';
import 'package:ascent/core/travel/trip_share.dart';
import 'package:ascent/core/travel/trip_talk.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'trip_fixtures.dart';

class _Ai implements AiTransport {
  Map<String, dynamic>? asked;
  Map<String, dynamic> reply = {};
  @override
  Future<Map<String, dynamic>> send(Map<String, dynamic> body) async {
    asked = body;
    return reply;
  }
}

void main() {
  late AppDatabase db;
  late TripPlanService s;
  late TripTalk talk;
  late String id;
  final now = DateTime(2026, 12, 16, 10);
  final fri = DateTime(2026, 12, 18);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    s = TripPlanService(db, clock: () => now);
    talk = TripTalk(s, FakeScout(), clock: () => now);
    final facts = await FakeScout()
        .scout(amarkantak, from: jabalpur, start: fri, days: 3)
        .last;
    id = await s.save(
      to: amarkantak,
      from: jabalpur,
      start: fri,
      days: 3,
      facts: facts,
      people: ['Ravi'],
    );
  });
  tearDown(() => db.close());

  Future<TripPlan> plan() async => (await s.plan(id))!;
  Future<String> say(String t, [TalkStep step = TalkStep.free]) async =>
      (await talk.say(id, t, step)).map((l) => l.text).join(' ');

  test('a pace with "with" in it adds nobody', () async {
    await say('Slow, with free afternoons', TalkStep.pace);
    expect((await plan()).trip.people, hasLength(2));
    await say('Full, see everything', TalkStep.pace);
    expect((await plan()).pace, TripPace.full);
  });

  test('a place moves to a day; the trip keeps its dates', () async {
    await say('move kapildhara to sunday');
    var p = await plan();
    final falls = p.stops.singleWhere((x) => x.name == 'Kapildhara Falls');
    expect(falls.day, DateTime(2026, 12, 20));
    expect(p.start, fri);
    expect(p.dayCount, 3);
    await say('kapildhara on day 2');
    p = await plan();
    expect(
      p.stops.singleWhere((x) => x.name == 'Kapildhara Falls').day,
      DateTime(2026, 12, 19),
    );
    expect(await say('move kapildhara to wednesday'), contains('Which of'));
  });

  test('days, people, way, and leaving out', () async {
    await say('make it 4 days');
    expect((await plan()).dayCount, 4);
    await say('add Neha and Sam too');
    expect(
      (await plan()).trip.people.map((x) => x.name),
      containsAll(['Ravi', 'Neha', 'Sam']),
    );
    await say('we will go by train');
    expect((await plan()).way!.name, 'train');
    await say('skip the temples');
    expect(
      (await plan()).stops.where((x) => x.name.contains('emple')),
      isEmpty,
    );
  });

  test('two wishes in one line are both done', () async {
    final said = await say('Add one more day and skip kapildhara');
    final p = await plan();
    expect(p.dayCount, 4);
    expect(p.stops.where((x) => x.name.contains('Kapildhara')), isEmpty);
    expect(said, contains('Left out'));
    await say('make it 2 days, go by train');
    expect(((await plan()).dayCount, (await plan()).way), (2, TripWay.train));
    await say('one day less');
    expect((await plan()).dayCount, 1);
  });

  test('a slow trip with more temples gets both', () async {
    await say('skip the temples');
    final said = await say('I want a slow trip with more temples');
    final p = await plan();
    expect(p.pace, TripPace.slow);
    expect(p.stops.where((x) => x.name.contains('emple')), isNotEmpty);
    expect(said, contains('Slow days'));
  });

  test('a place left out stays out when the pace changes', () async {
    bool has(TripPlan p) => p.stops.any((x) => x.name.contains('Kapildhara'));
    await say('skip kapildhara');
    await say('slow days');
    await say('full, see everything');
    expect(has(await plan()), isFalse);
    expect((await plan()).stops, isNotEmpty);
    // Asked for again, it is back, and the planner may move it freely.
    await say('add kapildhara');
    expect(has(await plan()), isTrue);
    await say('slow days');
    expect(has(await plan()), isTrue);
  });

  test('questions change nothing', () async {
    final before = (await plan()).stops.map((x) => (x.name, x.day)).toList();
    expect(await say('will it rain on saturday?'), contains('Rain on 1 of 3'));
    expect(await say('how far is the station?'), contains('Pendra Road'));
    expect((await plan()).stops.map((x) => (x.name, x.day)), before);
  });

  test('without AI it says what it can do; with it, names stay here', () async {
    expect(await say('hmm ok whatever'), contains('I can change'));
    final ai = _Ai()
      ..reply = {
        'content': [
          {
            'type': 'tool_use',
            'input': {
              'remove': ['Kapildhara Falls', 'Not a place'],
              'reply': 'Done, easier on the knees.',
            },
          },
        ],
      };
    talk = TripTalk(s, FakeScout(), ai: ai, clock: () => now);
    expect(await say('my knees hurt these days sadly'), contains('knees'));
    expect(
      (await plan()).stops.map((x) => x.name),
      isNot(contains('Kapildhara Falls')),
    );
    expect('${ai.asked}', isNot(contains('Ravi')));
  });

  test('a plan joins the trip its ticket began, and fits a new one', () async {
    final b = BookingService(db, clock: () => now);
    const parser = TicketParser();
    final got = await b.save(
      parser.parse('''
Electronic Reservation Slip
PNR 2453180967 Train No 18235
From JABALPUR (JBP) To PENDRA ROAD (PND)
Departure 06:10 18-Dec-2026 Arrival 11:40 18-Dec-2026
1 ARUN SINGH 28 M CNF/S4/33/LOWER''', now: now),
      newTrip: true,
    );
    final facts = (await plan()).facts;
    final same = await s.save(
      to: amarkantak,
      from: jabalpur,
      start: fri,
      days: 3,
      facts: facts,
      tripId: got.tripId,
    );
    expect(same, got.tripId);
    var p = (await s.plan(same))!;
    expect(p.bookings, hasLength(1));
    // Out of the station, then the road: not before half past twelve.
    for (final x in p.on(fri)) {
      expect(x.startMin, greaterThan(12 * 60 + 25));
    }
    // Arranged by hand, then a later ticket home: the arrangement stays.
    final sat = DateTime(2026, 12, 19);
    final order = p.on(sat).reversed.map((x) => x.id).toList();
    for (final (n, x) in order.indexed) {
      await s.move(same, x, day: sat, index: n);
    }
    await b.save(
      parser.parse('''
Electronic Reservation Slip
PNR 2453180968 Train No 18236
From PENDRA ROAD (PND) To JABALPUR (JBP)
Departure 20:10 20-Dec-2026 Arrival 23:40 20-Dec-2026
1 ARUN SINGH 28 M CNF/S4/34/LOWER''', now: now),
      tripId: same,
    );
    await s.refit(same);
    p = (await s.plan(same))!;
    expect(p.on(sat).map((x) => x.id), order);
    expect(p.bookings, hasLength(2));
  });

  test('what friends get has the plan and nothing private', () async {
    final b = BookingService(db, clock: () => now);
    await b.save(
      const TicketParser().parse('''
Electronic Reservation Slip
PNR 2453180967 Train No 18235
From JABALPUR (JBP) To PENDRA ROAD (PND)
Departure 06:10 18-Dec-2026 Arrival 11:40 18-Dec-2026
1 ARUN SINGH 28 M CNF/S4/33/LOWER
Total Fare Rs. 640.00''', now: now),
      tripId: id,
    );
    final p = await plan();
    final text = planShareText(p);
    expect(text, contains('*Amarkantak*'));
    expect(text, contains('Kapildhara Falls'));
    expect(text, contains('18235'));
    expect(text, isNot(contains('2453180967')));
    expect(text, isNot(contains('640')));
    expect('${planPdf(p)}', isNot(contains('2453180967')));
  });

  test('a photo that comes later reaches the stop', () async {
    final p = await plan();
    await s.setFacts(
      id,
      p.facts.copyWith(
        places: [
          for (final x in p.facts.places)
            NearbyPlace(
              name: x.name,
              about: x.about,
              photo: 'https://x/${x.name}',
              lat: x.lat,
              lon: x.lon,
              meters: x.meters,
            ),
        ],
      ),
    );
    expect((await plan()).stops.every((x) => x.photo != null), isTrue);
  });

  test('deleting the trip leaves nothing behind', () async {
    await TravelService(db).deleteTrip(id);
    expect(await s.plan(id), isNull);
  });
}
