import 'dart:io';

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/day_planner.dart';
import 'package:ascent/core/travel/here_locator.dart';
import 'package:ascent/core/travel/hubs.dart';
import 'package:ascent/core/travel/nearby_finder.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/travel_web.dart';
import 'package:ascent/core/travel/trip_draft.dart';
import 'package:ascent/core/travel/trip_facts.dart';
import 'package:ascent/core/travel/trip_plan_service.dart';
import 'package:ascent/core/travel/trip_scout.dart';
import 'package:ascent/features/travel/plan/days_screen.dart' show sunAt;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'trip_fixtures.dart';

NearbyPlace place(String n, double la, double lo, [String? about]) =>
    NearbyPlace(name: n, lat: la, lon: lo, meters: 0, about: about);

// Amarkantak, roughly as it is.
final temple = place('Narmada temple', 22.675, 81.759, 'Temple');
final falls = place('Kapildhara', 22.70, 81.71, 'Waterfall');
final dudh = place('Dudhdhara', 22.703, 81.705, 'Waterfall');
final old = place('Kalachuri temples', 22.674, 81.758, 'Temples');
final yantra = place('Shri Yantra temple', 22.68, 81.765, 'Temple');
final son = place('Sonmuda viewpoint', 22.665, 81.775, 'Viewpoint');
final all = [temple, falls, dudh, old, yantra, son];

const to = PlacePick(
  name: 'Amarkantak',
  about: 'Hill station in Madhya Pradesh, India',
  lat: 22.675,
  lon: 81.759,
  india: true,
);
const delhi = PlacePick(name: 'Delhi', lat: 28.61, lon: 77.2, india: true);
TripFacts facts({int km = 900}) => TripFacts(
  story: 'A pilgrim town.',
  flyKm: km,
  station: const HubStop(
    code: 'PND',
    name: 'Pendra Road',
    km: 17,
    road: Road(28, 35),
  ),
  fromStation: const HubStop(code: 'NDLS', name: 'New Delhi', km: 3),
  airport: const HubStop(code: 'PAB', name: 'Bilaspur', km: 85, small: true),
  fromAirport: const HubStop(code: 'DEL', name: 'Delhi', km: 13),
  drive: const Road(1003, 870),
  weather: [
    for (var d = 19; d < 24; d++)
      DayWeather(
        day: DateTime(2026, 12, d),
        high: 24,
        low: 9,
        rain: 0,
        sunrise: 398,
        sunset: 17 * 60 + 23,
      ),
  ],
  places: all,
);

void main() {
  final day = DateTime(2026, 12, 20);

  group('stations and airports', () {
    final hubs = Hubs.parse(File('assets/travel/hubs.json').readAsStringSync());
    for (final (town, la, lo, station, airport) in [
      ('Amarkantak', 22.675, 81.759, 'PND', null),
      ('Calangute', 15.544, 73.755, 'THVM', 'GOI'),
      ('Orchha', 25.351, 78.64, 'JHS', null),
      ('Manali', 32.243, 77.189, 'KLK', 'KUU'),
      ('Leh', 34.15, 77.58, null, 'IXL'),
      ('Varkala', 8.738, 76.716, 'VAK', 'TRV'),
      ('Paris', 48.857, 2.352, null, 'CDG'),
    ]) {
      test(town, () {
        if (station != null) expect(hubs.station(la, lo)?.code, station);
        if (town == 'Paris') expect(hubs.station(la, lo), isNull);
        if (airport != null) expect(hubs.airport(la, lo)?.code, airport);
      });
    }
  });

  group('ways', () {
    test('a small airport with a long road loses to the train', () {
      expect(waysFor(facts(), india: true).first, TripWay.train);
    });
    test('no train abroad', () {
      expect(waysFor(facts(), india: false), isNot(contains(TripWay.train)));
    });
    test('just up the road is a drive', () {
      expect(waysFor(facts(km: 40), india: true).first, TripWay.drive);
    });
    test('facts survive being saved', () {
      final f = TripFacts.fromJson(facts().toJson());
      expect(f.station!.road!.minutes, 35);
      expect(f.airport!.small, isTrue);
      expect(f.on(day)!.sunset, 1043);
      expect(f.places.map((p) => p.name), all.map((p) => p.name));
    });
  });

  group('days', () {
    DayWindow w(int d, int from, int to) =>
        DayWindow(DateTime(2026, 12, d), from: from, to: to);

    test('nobody is out after a winter sunset', () {
      final r = planDays(
        all,
        [w(20, 12 * 60, 20 * 60), w(21, 9 * 60, 20 * 60)],
        lat: 22.675,
        lon: 81.759,
        pace: TripPace.full,
        sunset: (_) => 17 * 60 + 23,
      );
      for (final d in r.days) {
        for (final t in d) {
          expect(t.end, lessThanOrEqualTo(17 * 60 + 43));
          expect(t.late, isFalse);
        }
      }
    });

    test('stops follow each other with lunch and travel between', () {
      final t = timeDay(all, w(21, 9 * 60, 20 * 60), lat: 22.675, lon: 81.759);
      for (var i = 1; i < t.length; i++) {
        expect(t[i].start, greaterThanOrEqualTo(t[i - 1].end + t[i].travel));
      }
      expect(t.where((x) => x.lunchBefore), hasLength(1));
    });

    test('waterfalls next to each other share a day', () {
      final r = planDays(
        all,
        [w(20, 9 * 60, 1080), w(21, 9 * 60, 1080)],
        lat: 22.675,
        lon: 81.759,
      );
      final i = r.days.indexWhere((d) => d.any((t) => t.place == falls));
      expect(r.days[i].map((t) => t.place), contains(dudh));
    });

    test('what does not fit is handed back, never lost', () {
      final r = planDays(
        all,
        [w(20, 15 * 60, 17 * 60)],
        lat: 22.675,
        lon: 81.759,
      );
      expect(r.days.single.length + r.left.length, all.length);
      expect(r.left, isNotEmpty);
    });

    test('a place asked for by name goes in first', () {
      final r = planDays(
        all,
        [w(20, 15 * 60, 16 * 60 + 30)],
        lat: 22.675,
        lon: 81.759,
        must: {son.name},
      );
      expect(r.days.single.map((t) => t.place), contains(son));
    });
  });

  group('saved plans', () {
    late AppDatabase db;
    late TripPlanService s;
    final now = DateTime(2026, 12, 16, 10);
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      s = TripPlanService(db, clock: () => now);
    });
    tearDown(() => db.close());
    Future<String> make({int days = 4, List<String> people = const []}) =>
        s.save(
          to: to,
          from: delhi,
          start: DateTime(2026, 12, 19),
          days: days,
          facts: facts(),
          people: people,
        );

    test('an overnight journey leaves the first day free', () async {
      final p = (await s.plan(await make(people: ['Neha'])))!;
      expect(p.way, TripWay.train);
      expect(p.dayCount, 4);
      expect(p.on(DateTime(2026, 12, 19)), isEmpty);
      expect(p.on(day), isNotEmpty);
      expect(p.trip.people.map((x) => x.name), contains('Neha'));
      // The last day is for going home.
      for (final t in p.on(DateTime(2026, 12, 22))) {
        expect(t.startMin! + t.minutes!, lessThanOrEqualTo(15 * 60));
      }
    });

    test('a ticket that lands late moves the first stop later', () async {
      final id = await make();
      final b = BookingService(db, clock: () => now);
      const parser = TicketParser();
      await b.save(
        parser.parse('''
Electronic Reservation Slip
PNR 2453180967 Train No 12824
From DELHI NZM (NZM) To PENDRA ROAD (PND)
Departure 17:25 19-Dec-2026 Arrival 12:35 20-Dec-2026
1 ARUN SINGH 28 M CNF/S4/33/LOWER''', now: now),
        tripId: id,
      );
      await s.replan(id);
      final p = (await s.plan(id))!;
      expect(p.bookings, hasLength(1));
      for (final t in p.on(day)) {
        expect(t.startMin, greaterThanOrEqualTo(12 * 60 + 35 + 45 + 35));
      }
    });

    test('moving a stop changes only the two days it touches', () async {
      final id = await make();
      var p = (await s.plan(id))!;
      final a = p.on(day).first;
      final d21 = DateTime(2026, 12, 21), d22 = DateTime(2026, 12, 22);
      final before22 = p.on(d22).map((x) => (x.name, x.startMin)).toList();
      await s.move(id, a.id, day: d21, index: 0);
      p = (await s.plan(id))!;
      expect(p.on(day).map((x) => x.id), isNot(contains(a.id)));
      expect(p.on(d21).first.id, a.id);
      final t = p.on(d21);
      for (var i = 1; i < t.length; i++) {
        expect(t[i].startMin, greaterThan(t[i - 1].startMin!));
      }
      expect(p.on(d22).map((x) => (x.name, x.startMin)).toList(), before22);
    });

    test('a slower pace keeps what was asked for', () async {
      final id = await make();
      await s.setPace(id, TripPace.full);
      await s.addMust(id, son);
      await s.setPace(id, TripPace.slow);
      final p = (await s.plan(id))!;
      expect(p.stops.where((x) => x.must).map((x) => x.name), [son.name]);
      expect(p.stops.singleWhere((x) => x.must).day, isNotNull);
      for (final d in p.days) {
        expect(p.on(d).length, lessThanOrEqualTo(4));
      }
    });

    test('leaving a place out and changing dates', () async {
      final id = await make();
      await s.choose(id, [temple, falls]);
      var p = (await s.plan(id))!;
      expect(p.stops.map((x) => x.name).toSet(), {temple.name, falls.name});
      await s.setDates(id, DateTime(2026, 12, 26), 4);
      p = (await s.plan(id))!;
      expect(p.start, DateTime(2026, 12, 26));
      expect(p.stops.every((x) => x.day!.isAfter(p.start)), isTrue);
    });

    test('a deleted trip takes its plan along', () async {
      final id = await make(people: ['Ravi']);
      expect(await s.companions(), ['Ravi']);
      await TravelService(db, clock: () => now).deleteTrip(id);
      expect(await s.plan(id), isNull);
      expect(await s.companions(), isEmpty);
    });
  });

  group('answers from the web', () {
    test('the exact name, in India, with a photo comes first', () {
      final r = rankPlaces(
        'ooty',
        {
          'query': {
            'pages': {
              '1': {
                'index': 2,
                'title': 'Ooty Lake',
                'description': 'Lake in Tamil Nadu, India',
                'coordinates': [
                  {'lat': 11.4, 'lon': 76.68},
                ],
              },
              '2': {
                'index': 1,
                'title': 'Ooty',
                'description': 'Hill station in Tamil Nadu, India',
                'thumbnail': {'source': 'x'},
                'coordinates': [
                  {'lat': 11.41, 'lon': 76.69},
                ],
              },
              '3': {
                'index': 3,
                'title': 'Ooty railway station',
                'description': 'Railway station',
                'coordinates': [
                  {'lat': 11.41, 'lon': 76.69},
                ],
              },
            },
          },
        },
        {
          'results': [
            {
              'name': 'Udhagamandalam',
              'feature_code': 'PPL',
              'latitude': 11.41,
              'longitude': 76.69,
              'country_code': 'IN',
              'population': 233426,
              'admin1': 'Tamil Nadu',
              'country': 'India',
            },
          ],
        },
      );
      expect(r.first.name, 'Ooty');
      expect(r.first.india, isTrue);
      expect(r.map((p) => p.name), isNot(contains('Ooty railway station')));
    });

    test('beaches filed under a village count, and kinds are mixed', () {
      Map page(int i, String title, String about, double la, double lo) => {
        'index': i,
        'title': title,
        'description': about,
        'coordinates': [
          {'lat': la, 'lon': lo},
        ],
      };
      final beaches = {
        'query': {
          'pages': {
            '1': page(1, 'Calangute', 'Town in Goa, India', 15.54, 73.76),
            '2': page(2, 'Cabo Fort', 'Historic site in Goa', 15.08, 73.92),
          },
        },
      };
      expect(parseBeaches(beaches).map((b) => b.name), ['Calangute Beach']);
      final r = bestPlaces(
        wide: {
          'query': {
            'pages': {
              for (var i = 1; i < 6; i++)
                '$i': page(i, 'Fort $i', 'Fort in Goa', 15.4 + i / 50, 73.9),
              '9': page(9, 'Sun Temple', 'World Heritage Site', 15.5, 73.9),
            },
          },
        },
        beaches: beaches,
        guide: const [],
        near: const [],
        at: const LocationFix(15.4989, 73.8278),
        name: 'Goa',
      );
      expect(
        r.take(3).map((p) => p.name),
        containsAll(['Calangute Beach', 'Fort 1', 'Sun Temple']),
      );
    });

    test('a waterfall without an English name is still found', () {
      final near = {
        'query': {
          'pages': {
            '1': {
              'title': 'Q1',
              'entityterms': {
                'description': ['waterfall in India'],
              },
              'coordinates': [
                {'lat': 22.7, 'lon': 81.7},
              ],
            },
            '2': {
              'title': 'Q2',
              'entityterms': {
                'description': ['mountain in India'],
              },
              'coordinates': [
                {'lat': 22.7, 'lon': 81.7},
              ],
            },
          },
        },
      };
      expect(namelessSights(near), ['Q1']);
      final names = parseNames({
        'entities': {
          'Q1': {
            'labels': {
              'sv': {'value': 'Kapildhāra Falls'},
            },
          },
        },
      });
      final got = parseWikidata(
        near,
        const LocationFix(22.67, 81.75),
        names: names,
      );
      expect(got.values.single.name, 'Kapildhara Falls');
    });

    test('a long Indian road is not driven at highway speed', () {
      // Jabalpur to Amarkantak: about five hours with a stop.
      final r = roadTime(228000, 161 * 60, india: true);
      expect(r.km, 228);
      expect(r.minutes, inInclusiveRange(220, 280));
    });

    test('a city hides the hamlets that share its name', () {
      Map<String, Object?> at(double la, double lo, int people, String state) =>
          {
            'name': 'Jabalpur',
            'feature_code': 'PPL',
            'latitude': la,
            'longitude': lo,
            'country_code': 'IN',
            'population': people,
            'admin1': state,
            'country': 'India',
          };
      final r = rankPlaces('jabalpur', null, {
        'results': [
          at(24.1, 78.4, 0, 'Madhya Pradesh'),
          at(23.17, 79.95, 1267564, 'Madhya Pradesh'),
          at(21.5, 84.2, 0, 'Odisha'),
        ],
      });
      expect(r, hasLength(1));
      expect(r.single.lat, 23.17);
    });

    test('two spellings of one sight become one; neighbours stay', () {
      final m = mergeNearby([
        place('Hidimba Temple', 32.2480, 77.1800),
        place('Hidimba Devi Temple', 32.2484, 77.1806),
        place('Rahala waterfalls', 32.33, 77.21),
        place('Rehala Falls', 32.334, 77.213),
        place('Ooty Lake', 11.40, 76.68),
        place('Ooty Rose Garden', 11.401, 76.681),
      ]);
      expect(m, hasLength(4));
    });

    test('the story loses its brackets', () {
      expect(
        tidyStory(
          'Varanasi (Hindi: [ʋaːraːɳəsi] (listen)), or Kashi, is a city .',
        ),
        'Varanasi, or Kashi, is a city.',
      );
    });

    test('guide entries far away or without a place are skipped', () {
      final g = parseGuide('''
* {{see | name=Vithala Temple | lat=15.342 | long=76.475 | image=Hampi.jpg | content=Stone {{convert|1|m}} chariot }}
* {{see | name=Elsewhere | lat=10.0 | long=70.0 }}
* {{do | name=Nowhere | lat= | long= }}''', const LocationFix(15.335, 76.46));
      expect(g.single.name, 'Vithala Temple');
      expect(g.single.photo, contains('Hampi.jpg'));
    });

    test('typing leaves room for the plan, and a refusal is respected', () {
      var t = DateTime(2026);
      final b = WikiBudget(clock: () => t);
      for (var i = 0; i < 3; i++) {
        expect(b.spare(), isTrue);
        b.used();
      }
      expect(b.spare(), isFalse);
      expect(b.wait, Duration.zero);
      for (var i = 0; i < 6; i++) {
        b.used();
      }
      expect(b.wait.inSeconds, 61);
      t = t.add(const Duration(seconds: 62));
      expect(b.wait, Duration.zero);
      b.refused(50);
      expect(b.spare(), isFalse);
      expect(b.wait.inSeconds, 50);
    });
  });

  test('an old saved position is never taken for where you are', () {
    final now = DateTime(2026, 12, 16, 18);
    expect(freshFix(now.subtract(const Duration(minutes: 3)), now), isTrue);
    expect(freshFix(now.subtract(const Duration(hours: 5)), now), isFalse);
  });

  test('your own town needs no way there', () {
    TripDraft from(PlacePick? p) =>
        TripDraft(to: jabalpur, start: DateTime(2026, 12, 16), from: p);
    expect(from(jabalpur).atHome, isTrue);
    expect(from(amarkantak).atHome, isFalse);
    expect(from(null).atHome, isFalse);
  });

  test('the sun stands where it is today, and is gone at night', () {
    final w = DayWeather(
      day: DateTime(2026, 12, 16),
      high: 25,
      low: 11,
      rain: 0,
      sunrise: 6 * 60,
      sunset: 18 * 60,
    );
    expect(sunAt(w, DateTime(2026, 12, 16, 12)), .5);
    expect(sunAt(w, DateTime(2026, 12, 16, 19)), isNull);
    expect(sunAt(w, DateTime(2026, 12, 14, 19)), .3);
  });
}
