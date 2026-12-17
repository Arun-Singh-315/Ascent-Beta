import 'dart:async';
import 'dart:io';

import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/actions/open_apps.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/booking_providers.dart';
import 'package:ascent/core/travel/here_locator.dart';
import 'package:ascent/core/travel/hubs.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/travel_pics.dart';
import 'package:ascent/core/travel/trip_facts.dart';
import 'package:ascent/core/travel/trip_follow.dart';
import 'package:ascent/core/travel/trip_plan_service.dart';
import 'package:ascent/core/travel/trip_trail.dart';
import 'package:ascent/features/travel/live/live_screens.dart';
import 'package:ascent/features/travel/live/now_panel.dart';
import 'package:ascent/features/travel/live/trail_map.dart';
import 'package:ascent/features/travel/trip_screen.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'trip_fixtures.dart';

class _Apps extends OpenApps {
  final seen = <Uri>[];
  @override
  Future<bool> view(Uri uri, {String? package}) async {
    seen.add(uri);
    return true;
  }
}

class _Gps implements TrailSource {
  HereProblem? problem;
  final asked = <bool>[];
  final out = StreamController<Fix>.broadcast();
  @override
  Future<HereProblem?> ready({required bool ask}) async {
    asked.add(ask);
    return problem;
  }

  @override
  Stream<Fix> fixes(Duration every) => out.stream;
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late TrailService trail;
  late Hubs hubs;
  var now = DateTime(2026, 12, 19, 10);
  DateTime clock() => now;

  // Two sights of the fixture trip, and a tea stall on the road between.
  const falls = (22.70, 81.71), tea = (22.69, 81.735);

  setUpAll(() {
    hubs = Hubs.parse(File('assets/travel/hubs.json').readAsStringSync());
  });
  setUp(() {
    now = DateTime(2026, 12, 19, 10);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    trail = TrailService(db, clock: clock, hubs: () async => hubs);
  });
  tearDown(() => db.close());

  Future<String> make({DateTime? start}) async {
    final s = start ?? DateTime(2026, 12, 19);
    final f = await FakeScout()
        .scout(amarkantak, from: jabalpur, start: s, days: 3)
        .last;
    return trail.plans.save(
      to: amarkantak,
      from: jabalpur,
      start: s,
      days: 3,
      facts: f,
      people: ['Ravi'],
    );
  }

  Future<String> train(
    String trip, {
    required DateTime start,
    required DateTime end,
    String from = 'Jabalpur (JBP)',
    String to = 'Pendra Road (PND)',
  }) async => (await trail.plans.bookings.save(
    TicketDraft(
      kind: BookingKind.train,
      title: 'Narmada Express',
      number: '18233',
      from: from,
      to: to,
      start: start,
      startTimed: true,
      end: end,
      endTimed: true,
    ),
    tripId: trip,
  )).id;

  Future<bool> at(String trip, (double, double) p, DateTime t, {double a = 8}) {
    now = t;
    return trail.add(trip, (lat: p.$1, lon: p.$2, accuracy: a, at: t));
  }

  DateTime t(int h, [int m = 0]) => DateTime(2026, 12, 19, h, m);

  group('the path', () {
    test('a quiet phone at one spot is a stay until it moves on', () async {
      final id = await make();
      await at(id, falls, t(10));
      await at(id, (22.7001, 81.7101), t(10, 2));
      // Nothing for 40 minutes: it was lying still. Then 300 m on.
      await at(id, (22.7025, 81.7115), t(10, 42));
      final p = pausesOf(await trail.path(id));
      expect(p.single.minutes, 42);
    });

    test('driving off from a visit still counts the visit', () async {
      final id = await make();
      await at(id, falls, t(10));
      // Twelve still minutes, then the car's first reading 700 m away.
      await at(id, (22.7063, 81.71), t(10, 12));
      expect(pausesOf(await trail.path(id)).single.minutes, 12);
    });

    test('a long silence that ends far away proves nothing', () async {
      final id = await make();
      await at(id, falls, t(10));
      await at(id, (22.9, 81.9), t(13));
      expect(pausesOf(await trail.path(id)), isEmpty);
    });

    test('vague, repeated and impossible readings are dropped', () async {
      final id = await make();
      expect(await at(id, falls, t(10)), isTrue);
      expect(await at(id, (22.71, 81.71), t(10, 1), a: 900), isFalse);
      expect(await at(id, (22.71, 81.71), t(10)), isFalse);
      now = t(10).add(const Duration(seconds: 20));
      expect(await at(id, (23.9, 81.71), now), isFalse);
      expect(await trail.path(id), hasLength(1));
    });
  });

  group('places seen', () {
    test('standing at a planned place adds it once and ticks it off', () async {
      final id = await make();
      await at(id, falls, t(10));
      await trail.settle(id, following: true);
      expect((await trail.plans.travel.trip(id))!.visits, isEmpty);
      now = t(10, 25);
      await trail.settle(id, following: true);
      await trail.settle(id, following: true);
      final v = (await trail.plans.travel.trip(id))!.visits.single;
      expect((v.name, v.at), ('Kapildhara Falls', t(10)));
      final stop = (await trail.plans.plan(
        id,
      ))!.stops.firstWhere((s) => s.name == 'Kapildhara Falls');
      expect(stop.doneAt, isNotNull);
      // Undo puts both back.
      await trail.unsee(stop.id, v.id);
      expect((await trail.plans.travel.trip(id))!.visits, isEmpty);
    });

    test('passing by or sleeping next door does not count', () async {
      final id = await make();
      await at(id, falls, t(10));
      await at(id, tea, t(10, 5));
      await trail.settle(id);
      await at(id, (22.675, 81.759), t(23));
      now = t(23, 50);
      await trail.settle(id, following: true);
      expect((await trail.plans.travel.trip(id))!.visits, isEmpty);
    });

    test('an unplanned stop is asked about once', () async {
      final id = await make();
      await at(id, tea, t(11));
      await at(id, (22.6915, 81.7365), t(11, 25));
      await at(id, falls, t(11, 35));
      final s = (await trail.unknownStop(id))!;
      expect(s.minutes, 25);
      await trail.nameStop(id, s, 'Tea break', kind: 'food');
      expect(await trail.unknownStop(id), isNull);
      expect(
        (await trail.plans.travel.trip(id))!.visits.single.name,
        'Tea break',
      );
    });

    test('a stop waved away never comes back', () async {
      final id = await make();
      await at(id, tea, t(11));
      await at(id, (22.6915, 81.7365), t(11, 25));
      await trail.skipStop((await trail.unknownStop(id))!);
      expect(await trail.unknownStop(id), isNull);
    });

    test('a train halted at a signal is not a stop', () async {
      final id = await make();
      await train(id, start: t(8), end: t(13));
      await at(id, (23.3, 80.9), t(10));
      await at(id, (23.3015, 80.9), t(10, 30));
      expect(await trail.unknownStop(id), isNull);
    });
  });

  test('the road from a station is only for that station', () {
    const hub = HubStop(code: 'PND', name: 'Pendra Road', km: 17);
    expect(isHub(hub, 'Pendra Road (PND)'), isTrue);
    expect(isHub(hub, 'PENDRA ROAD'), isTrue);
    expect(isHub(hub, 'Katni (KTE)'), isFalse);
    expect(isHub(hub, ''), isFalse);
  });

  group('on the train', () {
    Future<TripMoment> moment(String id) async => tripMoment(
      (await trail.plans.travel.trip(id))!,
      plan: await trail.plans.plan(id),
      bookings: await trail.plans.bookings.bookings(tripId: id),
      path: await trail.path(id),
      hubs: hubs,
      now: now,
    );

    final jbp = hubs0('JBP'), pnd = hubs0('PND');
    (double, double) along(double k) {
      final a = jbp(hubs), b = pnd(hubs);
      return (a.lat + (b.lat - a.lat) * k, a.lon + (b.lon - a.lon) * k);
    }

    test('before it leaves, then on the way, then there', () async {
      final id = await make();
      await train(id, start: t(12), end: t(16));
      now = t(9);
      final out = await moment(id);
      expect(out.phase, TripPhase.setOut);
      expect(out.leaveAt!.isBefore(t(11, 30)), isTrue);
      now = t(13);
      expect((await moment(id)).phase, TripPhase.riding);
      expect((await moment(id)).progress, isNull, reason: 'no location');
      now = t(16, 20);
      expect((await moment(id)).phase, TripPhase.landed);
      now = t(18);
      expect((await moment(id)).phase, TripPhase.there);
    });

    test('speed gives the arrival, and says when it runs late', () async {
      final id = await make();
      final b = await train(id, start: t(8), end: t(11));
      // Half the way at 11: it should have been there by now.
      await at(id, along(.4), t(10, 35));
      await at(id, along(.5), t(11));
      final m = await moment(id);
      expect(m.phase, TripPhase.riding);
      expect(m.ride!.id, b);
      expect(m.progress!.done, closeTo(.5, .03));
      expect(m.progress!.eta!.isAfter(t(12)), isTrue);
      expect(m.progress!.lateBy, greaterThan(60));
    });

    test('GPS sleeps ten minutes on a journey, five out and about', () async {
      final id = await make();
      await train(id, start: t(8), end: t(11));
      now = t(9);
      expect((await trail.pace(id)).inMinutes, 10);
      now = t(15);
      expect((await trail.pace(id)).inMinutes, 5);
      now = t(23);
      expect((await trail.pace(id)).inMinutes, 10);
    });

    test('just left after a wait at the station: on time', () async {
      final id = await make();
      await train(id, start: t(8), end: t(11));
      await at(id, along(0), t(7, 35));
      await at(id, along(.01), t(8, 3));
      final m = await moment(id);
      expect(m.progress!.lateBy, 0);
      expect(m.progress!.soonest, t(11));
    });

    test('a long halt makes it late, and the alarm errs early', () async {
      final id = await make();
      await train(id, start: t(8), end: t(11));
      await at(id, along(.2), t(8, 36));
      now = t(9, 10);
      final g = (await moment(id)).progress!;
      expect(g.lateBy, inInclusiveRange(30, 38));
      expect(g.eta!.isAfter(t(11, 28)), isTrue);
      // It could still make the time up.
      expect(g.soonest, t(11));
      // An hour on and still standing, it can't.
      await at(id, along(.21), t(10, 10));
      final later = (await moment(id)).progress!;
      expect(later.soonest!.isAfter(t(11, 40)), isTrue);
      expect(later.soonest!.isBefore(later.eta!), isTrue);
    });

    test('near the station it has arrived, even early', () async {
      final id = await make();
      await train(id, start: t(8), end: t(11));
      await at(id, along(1), t(10, 40));
      expect((await moment(id)).phase, TripPhase.landed);
    });

    test('the wake-up rings by the clock, and follows a late train', () async {
      final id = await make();
      final b = await train(id, start: t(8), end: t(13));
      now = t(9);
      final c = trail.checks;
      expect(await c.setWake(id, b, 'Pendra Road', t(13)), isTrue);
      Future<Reminder> ring() => db.select(db.reminderTable).getSingle();
      expect((await ring()).scheduledAt, t(12, 30));
      expect((await ring()).alarmEnabled, isTrue);
      await c.moveWake(id, b, t(13, 5));
      expect((await ring()).scheduledAt, t(12, 30), reason: 'near enough');
      await c.moveWake(id, b, t(14));
      expect((await ring()).scheduledAt, t(13, 30));
      await c.moveWake(id, b, t(13, 55));
      expect((await ring()).scheduledAt, t(13, 25), reason: 'never late');
      expect(await c.checks(id), isEmpty, reason: 'never on a list');
      await c.setWake(id, b, 'Pendra Road', null);
      expect(await db.select(db.reminderTable).get(), isEmpty);
    });

    test('a late train moves the day along with it', () async {
      final id = await make();
      final b = await train(id, start: t(6), end: t(9));
      await trail.plans.refit(id);
      final p = (await trail.plans.plan(id))!;
      final first = p.on(p.start).first.startMin!;
      await trail.plans.refit(id, arrivals: {b: t(12)});
      final q = (await trail.plans.plan(id))!;
      expect(q.on(q.start).first.startMin!, greaterThan(first + 60));
      // The ticket still says what it said.
      expect(q.bookings.single.row.endAt, t(9));
    });
  });

  group('planning on the day itself', () {
    int first(TripPlan p, DateTime d) => p.on(d).first.startMin!;

    test('leaving today, the road is driven before the first place', () async {
      now = t(9);
      final id = await make();
      final p = (await trail.plans.plan(id))!;
      final road = p.facts.drive!.minutes;
      for (final s in p.on(p.start)) {
        expect(s.startMin, greaterThanOrEqualTo(9 * 60 + road));
      }
    });

    test('set out in the evening and day one is for the road', () async {
      now = t(17);
      final id = await make();
      final p = (await trail.plans.plan(id))!;
      expect(p.on(p.start), isEmpty);
      expect(p.on(DateTime(2026, 12, 20)), isNotEmpty);
    });

    test('re-planning mid-trip never uses hours that are gone', () async {
      now = DateTime(2026, 12, 17, 10);
      final id = await make(start: DateTime(2026, 12, 18));
      now = t(12);
      await trail.plans.replan(id);
      final p = (await trail.plans.plan(id))!;
      expect(p.on(DateTime(2026, 12, 18)), isEmpty);
      expect(first(p, t(0)), greaterThanOrEqualTo(12 * 60));
    });

    test('a place already seen keeps its time', () async {
      now = DateTime(2026, 12, 17, 10);
      final id = await make(start: DateTime(2026, 12, 18));
      final day = DateTime(2026, 12, 19);
      final s = (await trail.plans.plan(id))!.on(day).first;
      now = t(11);
      await trail.seen(id, s);
      now = t(13);
      await trail.plans.refit(id);
      final p = (await trail.plans.plan(id))!;
      final same = p.stops.firstWhere((x) => x.id == s.id);
      expect(same.startMin, s.startMin);
      for (final x in p.on(day).where((x) => x.doneAt == null)) {
        expect(x.startMin, greaterThanOrEqualTo(13 * 60));
      }
    });
  });

  test('stations are found the way tickets write them', () {
    expect(hubs.named('Pendra Road (PND)')!.code, 'PND');
    expect(hubs.named('PND')!.code, 'PND');
    expect(hubs.named('JABALPUR JN')!.name, contains('Jabalpur'));
    expect(hubs.named('Nowhere at all'), isNull);
    expect(hubs.named(null), isNull);
  });

  test('a deleted trip comes back whole with Undo', () async {
    final id = await make(start: DateTime(2026, 12, 25));
    final b = await train(
      id,
      start: DateTime(2026, 12, 25, 12),
      end: DateTime(2026, 12, 25, 16),
    );
    await trail.plans.bookings.setReminder(b, on: true);
    await trail.checks.ensure(id);
    await trail.checks.setNudge(id, on: true);
    await at(id, falls, t(10));
    final s = trail.plans;
    await s.travel.addVisit(name: 'Falls', tripId: Value(id));
    await s.travel.addBill(tripId: id, title: 'Dinner', amount: 400);
    final lists = (await trail.checks.checks(id)).length;
    now = t(11);
    final when = await s.travel.deleteTrip(id);
    expect(await s.plan(id), isNull);
    expect(await trail.path(id), isEmpty);
    expect(await db.select(db.reminderTable).get(), isEmpty);
    await trail.checks.restoreTrip(id, when);
    final t2 = (await s.travel.trip(id))!;
    expect((t2.total, t2.visits.length), (400, 1));
    expect((await s.plan(id))!.stops, isNotEmpty);
    expect(await trail.path(id), hasLength(1));
    expect((await trail.checks.checks(id)).length, lists);
    expect(await db.select(db.reminderTable).get(), hasLength(2));
  });

  group('screens', () {
    late ProviderContainer box;
    late _Apps apps;
    late _Gps gps;
    late GoRouter router;

    Future<void> flush(WidgetTester t) async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await t.pump(const Duration(milliseconds: 120));
      }
    }

    Future<void> open(
      WidgetTester t,
      String at, {
      bool dark = false,
      double scale = 1,
      Size size = const Size(390, 844),
    }) async {
      t.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      apps = _Apps();
      gps = _Gps();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      box = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          travelPicsProvider.overrideWithValue(null),
          openAppsProvider.overrideWithValue(apps),
          trailSourceProvider.overrideWithValue(gps),
          hubsProvider.overrideWith((ref) async => hubs),
          trailServiceProvider.overrideWithValue(
            TrailService(db, hubs: () async => hubs),
          ),
          travelAskAlertsProvider.overrideWithValue(() async => true),
        ],
      );
      addTearDown(box.dispose);
      router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Scaffold()),
          GoRoute(
            path: '/travel/trip',
            builder: (_, s) => TripScreen(id: s.uri.queryParameters['id']!),
          ),
          GoRoute(
            path: '/travel/plan/:step',
            builder: (_, s) {
              final q = s.uri.queryParameters, id = q['id']!;
              return switch (s.pathParameters['step']) {
                'papers' => PapersScreen(id: id),
                'hub' => ShareHubScreen(id: id),
                'late' => LateScreen(
                  id: id,
                  booking: q['booking']!,
                  arrives: DateTime.fromMillisecondsSinceEpoch(
                    int.parse(q['at']!),
                  ),
                ),
                final x => Scaffold(body: Text('$x')),
              };
            },
          ),
        ],
      );
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: box,
          child: MaterialApp.router(
            theme: dark ? AscentTheme.dark() : AscentTheme.light(),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c).copyWith(
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: child!,
            ),
            routerConfig: router,
          ),
        ),
      );
      await flush(t);
      router.push(at);
      await flush(t);
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    }

    Future<String> today(WidgetTester t) async {
      // Planned the day before, so today is full whatever the hour.
      final real = DateTime.now();
      now = real.subtract(const Duration(days: 1));
      final id = (await t.runAsync(
        () => make(start: DateTime(real.year, real.month, real.day)),
      ))!;
      now = real;
      return id;
    }

    testWidgets('following is asked for, shown, and starts once', (t) async {
      final id = await today(t);
      await open(t, '/travel/trip?id=$id');
      expect(gps.asked, isEmpty, reason: 'never without a tap');
      await t.tap(find.byKey(const ValueKey('trip_follow')));
      await flush(t);
      expect(gps.asked, [true]);
      expect(find.byKey(const ValueKey('trip_live')), findsOneWidget);
      gps.out.add((
        lat: falls.$1,
        lon: falls.$2,
        accuracy: 6,
        at: DateTime.now(),
      ));
      await flush(t);
      expect(find.byType(TrailMap), findsOneWidget);
      expect(find.text('You’re at Kapildhara Falls'), findsOneWidget);
      await t.runAsync(() => box.read(tripFollowProvider.notifier).stop());
      await close(t);
    });

    testWidgets('one main button; papers, lists and sharing under More', (
      t,
    ) async {
      final id = await today(t);
      await open(t, '/travel/trip?id=$id');
      for (final k in ['trip_here', 'trip_add_bill', 'trip_things']) {
        expect(find.byKey(ValueKey(k)), findsOneWidget);
      }
      for (final name in [
        'Papers and emergency',
        'Lists',
        'Add a place by name',
        'Share with friends',
      ]) {
        await Scrollable.ensureVisible(
          t.element(find.byKey(const ValueKey('trip_things'))),
          alignment: .5,
        );
        await t.pump();
        await t.tap(find.byKey(const ValueKey('trip_things')));
        await flush(t);
        expect(find.text(name), findsOneWidget);
        if (name == 'Papers and emergency') {
          await t.tap(find.text(name));
          await flush(t);
          expect(find.byType(PapersScreen), findsOneWidget);
          router.pop();
        } else {
          await t.tapAt(const Offset(10, 10));
        }
        await flush(t);
      }
      await close(t);
    });

    testWidgets('a refusal says what to do', (t) async {
      final id = await today(t);
      await open(t, '/travel/trip?id=$id');
      gps.problem = HereProblem.permissionDenied;
      await t.tap(find.byKey(const ValueKey('trip_follow')));
      await flush(t);
      expect(find.textContaining('needs your location'), findsOneWidget);
      await close(t);
    });

    testWidgets('papers work without a plan: help is one tap', (t) async {
      final id = (await t.runAsync(
        () => trail.plans.travel.createTrip(name: 'Goa'),
      ))!;
      await open(t, '/travel/plan/papers?id=$id');
      await t.tap(find.byKey(const ValueKey('papers_112')));
      await flush(t);
      expect('${apps.seen.single}', 'tel:112');
      await close(t);
    });

    for (final dark in [false, true]) {
      testWidgets('small phone, big text, ${dark ? 'dark' : 'light'}', (
        t,
      ) async {
        final id = await today(t);
        final day = DateTime(now.year, now.month, now.day);
        final b = (await t.runAsync(
          () => train(
            id,
            start: now.subtract(const Duration(hours: 2)),
            end: now.add(const Duration(minutes: 5)),
          ),
        ))!;
        final late = day.add(const Duration(hours: 13)).millisecondsSinceEpoch;
        for (final at in [
          '/travel/trip?id=$id',
          '/travel/plan/papers?id=$id',
          '/travel/plan/hub?id=$id',
          '/travel/plan/late?id=$id&booking=$b&at=$late',
        ]) {
          await open(t, at, dark: dark, scale: 2, size: const Size(320, 640));
          expect(t.takeException(), isNull, reason: at);
          for (var i = 0; i < 6; i++) {
            final s = find.byType(Scrollable);
            if (s.evaluate().isEmpty) break;
            await t.drag(s.first, const Offset(0, -420));
            await t.pump(const Duration(milliseconds: 60));
            expect(t.takeException(), isNull, reason: '$at after $i');
          }
        }
        await close(t);
      });
    }
  });
}

Hub Function(Hubs) hubs0(String code) =>
    (h) => h.named(code)!;
