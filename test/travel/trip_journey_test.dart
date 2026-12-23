import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/booking_providers.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/travel_pics.dart';
import 'package:ascent/core/travel/travel_story.dart' show tripVerdict;
import 'package:ascent/core/travel/trip_checks.dart';
import 'package:ascent/core/travel/trip_facts.dart';
import 'package:ascent/core/travel/trip_plan_service.dart';
import 'package:ascent/core/travel/trip_ready.dart';
import 'package:ascent/features/travel/booking/bookings_screen.dart';
import 'package:ascent/features/travel/journey/trip_done.dart';
import 'package:ascent/features/travel/journey/trip_guide.dart';
import 'package:ascent/features/travel/ready/lists_screen.dart';
import 'package:ascent/features/travel/story/story_screens.dart';
import 'package:ascent/features/travel/journey/trip_journey.dart';
import 'package:ascent/features/travel/plan/plan_look.dart' show planDay;
import 'package:ascent/features/travel/plan/plan_steps.dart';
import 'package:ascent/features/travel/travel_screen.dart';
import 'package:ascent/shared/icons/app_icons.dart';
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

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late TripPlanService plans;
  late TripCheckService checks;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    plans = TripPlanService(db);
    checks = TripCheckService(db);
  });
  tearDown(() => db.close());

  DateTime day(int n) {
    final d = DateTime.now();
    return DateTime(d.year, d.month, d.day + n);
  }

  Future<String> make({int inDays = 6, int days = 3}) async {
    final s = day(inDays);
    final f = await FakeScout()
        .scout(amarkantak, from: jabalpur, start: s, days: days)
        .last;
    final id = await plans.save(
      to: amarkantak,
      from: jabalpur,
      start: s,
      days: days,
      facts: f,
      people: ['Ravi'],
    );
    await plans.setWay(id, TripWay.train);
    return id;
  }

  Future<String> book(
    String trip,
    BookingKind kind,
    DateTime at, {
    DateTime? end,
    String? from,
    String? to,
    String title = 'Ticket',
  }) async => (await plans.bookings.save(
    TicketDraft(
      kind: kind,
      title: title,
      from: from,
      to: to,
      start: at,
      startTimed: true,
      end: end,
    ),
    tripId: trip,
  )).id;

  Future<TripJourney> read(String id, {DateTime? now}) async =>
      (await readJourney(checks, id, now: now))!;

  Future<List<Reminder>> rings() => db.select(db.reminderTable).get();

  test('asks one thing at a time, in order, and every answer counts', () async {
    final id = await make();
    var j = await read(id);
    expect(j.need, TripNeed.go);
    expect(j.step(TripStep.where).state, StepMark.done);
    expect(j.step(TripStep.see).state, StepMark.done, reason: 'planned');

    // Booked.
    await book(
      id,
      BookingKind.train,
      day(6).add(const Duration(hours: 7)),
      from: 'Jabalpur',
      to: 'Pendra Road',
    );
    j = await read(id);
    expect(j.need, TripNeed.back);
    expect(j.step(TripStep.way).tag, 'To book');
    expect(j.step(TripStep.way).lines.first, contains('Pendra Road'));

    // No ticket needed.
    await checks.choose(id, TripLeg.back, LegChoice.own);
    j = await read(id);
    expect(j.need, TripNeed.stay);
    expect(j.step(TripStep.way).state, StepMark.done);

    // Later: moves on, stays marked and comes back when all else is done.
    await checks.askLater(id, TripLeg.stay.what, leg: TripLeg.stay);
    expect((await rings()).map((r) => r.title), ['Book a room for Amarkantak']);
    j = await read(id);
    expect(j.need, TripNeed.ready);
    expect(j.step(TripStep.stay).tag, 'To book');
    for (final c in await checks.checks(id)) {
      await checks.tick(c.id, done: true);
    }
    j = await read(id);
    expect((j.need, j.again), (TripNeed.stay, true));

    // Booked after all: its reminder goes too.
    await book(
      id,
      BookingKind.stay,
      day(6),
      end: day(8),
      title: 'Hotel Shreemata Sadan',
    );
    j = await read(id);
    expect(j.need, TripNeed.none);
    expect(await checks.watchChoices(id).first, {TripLeg.back: LegChoice.own});
    expect(
      (await rings()).where((r) => r.title.startsWith('Book a room')),
      isEmpty,
    );
  });

  test('putting a thing off twice keeps one reminder', () async {
    final id = await make();
    await checks.askLater(id, TripLeg.go.what, leg: TripLeg.go);
    await checks.askLater(id, TripLeg.go.what, leg: TripLeg.go);
    expect(await rings(), hasLength(1));
    // It goes and comes back with the trip.
    final at = await plans.travel.deleteTrip(id);
    expect(await rings(), isEmpty);
    await checks.restoreTrip(id, at);
    expect(await rings(), hasLength(1));
    expect((await read(id)).step(TripStep.way).tag, 'To book');
  });

  test('a trip saved as is asks once, ten days before', () async {
    final far = await make(inDays: 40);
    final at = (await checks.askWhenDue(far))!;
    final d = day(30);
    expect(at, DateTime(d.year, d.month, d.day, 19));
    final asks = [
      for (final r in await rings())
        if (r.title.startsWith('Amarkantak:')) r,
    ];
    expect(asks.single.title, 'Amarkantak: getting there and a room');
    final j = await read(far);
    expect(j.step(TripStep.way).tag, 'To book');
    expect(j.step(TripStep.stay).tag, 'To book');
    // Nothing more is open: nothing more is asked.
    expect(await checks.askWhenDue(far), isNull);
    // A trip in four days: today, or tomorrow morning.
    final near = await make(inDays: 4);
    final soon = (await checks.askWhenDue(near))!;
    expect(soon.difference(DateTime.now()).inHours, lessThan(24));
  });

  test('reminders set themselves once, move, and go with the trip', () async {
    await db.medicineDao.insertMedicine(
      MedicineTableCompanion.insert(
        name: 'Thyroid',
        dosage: '1',
        scheduledTimes: '["08:00"]',
        startDate: day(0),
      ),
    );
    final id = await make(inDays: 10);
    await checks.setReminders(id);
    await checks.setReminders(id);
    Future<TripReminder> of(String word) async =>
        (await checks.watchReminders(id).first).singleWhere(
          (r) => r.title.contains(word),
        );
    expect((await of('medicines')).at, day(8).add(const Duration(hours: 18)));
    expect(
      (await rings()).where((r) => r.title.contains('Last check')),
      hasLength(1),
    );
    final n = (await rings()).length;

    // Off stays off.
    await checks.switchReminder((await of('milk')).id, on: false);
    await checks.setReminders(id);
    expect((await of('milk')).at, isNull);
    expect(await rings(), hasLength(n - 1));

    expect(
      await checks.remindMe(id, 'camera', day(9).add(const Duration(hours: 9))),
      isTrue,
    );
    expect(await checks.remindMe(id, 'late', day(-1)), isFalse);

    // Five days later: so are they.
    await plans.travel.editTrip(id, start: Value(day(15)), end: Value(day(17)));
    await checks.ensure(id);
    expect((await of('medicines')).at, day(13).add(const Duration(hours: 18)));
    expect((await of('Camera')).at, day(14).add(const Duration(hours: 9)));
    expect((await of('milk')).at, isNull);

    final gone = await plans.travel.deleteTrip(id);
    expect(await rings(), isEmpty);
    await checks.restoreTrip(id, gone);
    expect((await of('Camera')).at, isNotNull);
    expect((await of('milk')).at, isNull);
    // None of them are things to tick.
    expect(
      (await checks.checks(id)).where((c) => c.title.contains('Camera')),
      isEmpty,
    );
  });

  test('by road needs no tickets; a day out needs no room', () async {
    final id = await make(days: 1);
    // The plan's own guess is not an answer.
    await plans.setWay(id, TripWay.drive);
    expect((await read(id)).need, TripNeed.go);
    await checks.goBy(id, TripWay.drive);
    final j = await read(id);
    expect(j.step(TripStep.way).lines, ['By road, 228 km']);
    expect(j.step(TripStep.stay).lines, ['Back the same day']);
    expect(j.need, TripNeed.ready);
  });

  test('on the road, back home, and closed', () async {
    final id = await make();
    var j = await read(id, now: day(7).add(const Duration(hours: 10)));
    expect(j.need, TripNeed.live);
    expect(j.step(TripStep.live).lines, ['Day 2 of 3']);
    expect(j.step(TripStep.way).state, StepMark.later);
    j = await read(id, now: day(10));
    expect(j.need, TripNeed.end);
    expect(j.step(TripStep.way).tag, isNull, reason: 'too late to book');
    await plans.travel.endTrip(id);
    j = await read(id, now: day(10));
    expect(j.need, TripNeed.none);
    expect(j.steps.last.state, StepMark.done);
  });

  test('the trip in words, and its report in a sentence', () async {
    final id = await make();
    final j = (await readJourney(checks, id))!;
    final said = tripBrief(j, DateTime.now());
    expect(said, contains('**Amarkantak, 6 days to go**'));
    expect(said, contains('Next: how you get there.'));
    expect(said, contains(planDay.format(day(7))));

    await plans.travel.editTrip(id, budget: const Value(5000));
    await plans.travel.addBill(tripId: id, title: 'Cab', amount: 1200);
    final stops = (await plans.plan(id))!.stops;
    await plans.travel.addVisit(name: stops.first.name, tripId: Value(id));
    final t = (await plans.travel.trip(id))!;
    expect(
      tripVerdict(t, stops: stops, doses: (4, 4)),
      'You saw 1 of ${stops.where((s) => s.day != null).length} places, came '
      'home ₹3,800 under budget and took every medicine.',
    );
  });

  test('a trip only named gets planned first', () async {
    final id = await plans.travel.createTrip(
      name: 'Goa',
      start: day(5),
      end: day(7),
    );
    final j = await read(id);
    expect(j.need, TripNeed.places);
    expect(j.step(TripStep.ready).state, StepMark.ahead);
  });

  test('trips side by side: a clash, a day apart, or nothing to say', () async {
    Future<void> trip(String n, int a, int b) =>
        plans.travel.createTrip(name: n, start: day(a), end: day(b));
    await trip('Amarkantak', 8, 12);
    await trip('Varanasi', 13, 15);
    await trip('Munnar', 36, 39);
    var all = await plans.travel.trips();
    TripNeighbour? of(String n) =>
        tripNeighbour(all.singleWhere((t) => t.trip.name == n), all);
    expect(of('Amarkantak')!.title, 'Varanasi starts the day after');
    expect(of('Varanasi')!.title, 'Amarkantak ends the day before');
    expect(of('Munnar'), isNull);
    await trip('Goa', 11, 14);
    all = await plans.travel.trips();
    expect(of('Amarkantak')!.title, 'Goa is on the same days');
  });

  group('screens', () {
    late ProviderContainer box;
    late GoRouter router;
    String? at;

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
      String to, {
      bool dark = false,
      double scale = 1,
      Size size = const Size(390, 844),
    }) async {
      t.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = (await t.runAsync(SharedPreferences.getInstance))!;
      box = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          travelPicsProvider.overrideWithValue(null),
          travelAskAlertsProvider.overrideWithValue(() async => true),
        ],
      );
      addTearDown(box.dispose);
      at = null;
      router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const Scaffold()),
          GoRoute(
            path: '/home',
            builder: (_, _) => const Scaffold(body: Text('Home tab')),
          ),
          GoRoute(
            path: '/travel/plan/done',
            builder: (_, s) => TripDoneScreen(
              id: s.uri.queryParameters['id']!,
              what: TripDone.values.byName(s.uri.queryParameters['what']!),
            ),
          ),
          GoRoute(
            path: '/travel/plan/check',
            builder: (_, s) =>
                LastCheckScreen(id: s.uri.queryParameters['id']!),
          ),
          GoRoute(
            path: '/travel/plan/story',
            builder: (_, s) => StoryScreen(id: s.uri.queryParameters['id']!),
          ),
          GoRoute(path: '/travel', builder: (_, _) => const TravelScreen()),
          GoRoute(
            path: '/travel/trip',
            builder: (_, s) => TripScreen(id: s.uri.queryParameters['id']!),
          ),
          GoRoute(
            path: '/travel/bookings',
            builder: (_, s) =>
                BookingsScreen(tripId: s.uri.queryParameters['trip']!),
          ),
          GoRoute(
            path: '/travel/plan/way',
            builder: (_, s) => WayScreen(
              id: s.uri.queryParameters['id']!,
              back: s.uri.queryParameters['back'] == '1',
            ),
          ),
          GoRoute(
            path: '/travel/plan/guide',
            builder: (_, s) => TripGuideScreen(
              id: s.uri.queryParameters['id']!,
              saved: TripStep.values
                  .asNameMap()[s.uri.queryParameters['saved']],
              all: s.uri.queryParameters['all'] == '1',
            ),
          ),
          GoRoute(
            path: '/travel/:rest(.*)',
            builder: (_, s) {
              at = '${s.uri}';
              return const Scaffold();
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
      router.push(to);
      await flush(t);
    }

    Future<void> close(WidgetTester t) async {
      // Reads still under way would keep the database from closing.
      await flush(t);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    }

    Future<void> tap(WidgetTester t, String key) async {
      final f = find.byKey(ValueKey(key));
      if (f.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          f,
          150,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await Scrollable.ensureVisible(t.element(f), alignment: .5);
      await t.pump();
      await t.tap(f);
      await flush(t);
    }

    testWidgets('Travel opens on the trip; each answer brings the next', (
      t,
    ) async {
      final id = (await t.runAsync(make))!;
      await open(t, '/travel');
      expect(find.text('6 days to go'), findsOneWidget);
      expect(find.text('How are you getting there?'), findsOneWidget);
      await tap(t, 'leg_booked');
      expect(at, '/travel/add-booking?trip=$id&next=1');
      router.pop();
      await flush(t);
      await tap(t, 'leg_own');
      // Driving there is driving back too.
      expect(find.text('Where will you sleep?'), findsOneWidget);
      expect((await t.runAsync(() => plans.plan(id)))!.way, TripWay.drive);
      await t.tap(find.text('Undo'));
      await flush(t);
      expect(find.text('How are you getting there?'), findsOneWidget);
      expect((await t.runAsync(() => plans.plan(id)))!.way, TripWay.train);
      await tap(t, 'leg_later');
      expect(find.text('And coming home?'), findsOneWidget);
      router.go('/travel');
      await flush(t);
      // 4-stage momentum readiness bar & Book-in-apps launcher sit cleanly upfront.
      expect(find.byKey(const ValueKey('travel_hub_tabs')), findsOneWidget);
      expect(find.byKey(const ValueKey('trip_readiness_bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('travel_book_apps')), findsOneWidget);
      expect(find.text('1. Basics'), findsOneWidget);
      expect(find.text('2. Book'), findsOneWidget);
      expect(find.text('3. Days'), findsOneWidget);
      expect(find.text('4. Ready'), findsOneWidget);
      await t.tap(find.text('3. Days'));
      await flush(t);
      expect(at, '/travel/plan/places?id=$id');
      await close(t);
    });

    testWidgets('one question at a time, then the whole trip and a goodbye', (
      t,
    ) async {
      final id = (await t.runAsync(make))!;
      await open(t, '/travel/plan/guide?id=$id&saved=where');
      expect(find.text('Saved: Where and when'), findsOneWidget);
      expect(find.text('Step 2 of 5: Getting there and back'), findsOneWidget);
      await tap(t, 'leg_own');
      expect(find.text('Saved: Getting there and back'), findsOneWidget);
      expect(find.text('Step 3 of 5: Where you’ll sleep'), findsOneWidget);
      await tap(t, 'leg_later');
      expect(find.text('Your whole trip'), findsOneWidget);
      expect(find.text('Saved: Where you’ll sleep'), findsOneWidget);

      // It reminds about what this trip needs, and about anything else.
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('remind_text')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await t.enterText(
        find.byKey(const ValueKey('remind_text')),
        'call the driver',
      );
      await t.testTextInput.receiveAction(TextInputAction.done);
      await flush(t);
      await t.tap(find.byKey(const ValueKey('when_before')));
      await flush(t);
      expect(find.text('Call the driver'), findsOneWidget);
      expect(
        (await t.runAsync(rings))!.map((r) => r.title),
        contains(endsWith(': Call the driver')),
      );

      // Leaving says what is done and what is still open.
      await t.binding.handlePopRoute();
      await flush(t);
      expect(find.byKey(const ValueKey('trip_ready')), findsOneWidget);
      expect(find.textContaining('1 thing still open'), findsOneWidget);
      await tap(t, 'ready_done');
      // It ends on a page that says so, with every trip; nothing behind it
      // asks again.
      expect(find.byType(TripGuideScreen), findsNothing);
      expect(find.text('Amarkantak is saved'), findsOneWidget);
      expect(find.text('All your trips'), findsOneWidget);
      expect(find.byKey(ValueKey('done_trip_$id')), findsOneWidget);
      expect(find.byIcon(AppIcons.arrowBack), findsNothing);
      await t.binding.handlePopRoute();
      await flush(t);
      expect(find.text('Home tab'), findsOneWidget);
      await close(t);
    });

    testWidgets('the check and the report end there too', (t) async {
      final (ahead, over) = (await t.runAsync(() async {
        final a = await make(), b = await make(inDays: -5);
        await plans.travel.endTrip(b);
        return (a, b);
      }))!;
      await open(t, '/travel/plan/check?id=$ahead');
      for (var i = 0; i < 40; i++) {
        if (find.byKey(const ValueKey('check_finish')).evaluate().isNotEmpty) {
          break;
        }
        await t.tap(find.text('Yes, done'));
        await flush(t);
      }
      await tap(t, 'check_finish');
      expect(find.text('Your check is done'), findsOneWidget);
      router.push('/travel/plan/story?id=$over');
      await flush(t);
      await t.tap(find.byKey(const ValueKey('story_done')));
      await flush(t);
      expect(find.text('Amarkantak is finished'), findsOneWidget);
      await tap(t, 'done_home');
      expect(find.text('Home tab'), findsOneWidget);
      await close(t);
    });

    testWidgets('Back from Travel goes Home when nothing is behind it', (
      t,
    ) async {
      await t.runAsync(make);
      await open(t, '/travel');
      router.go('/travel');
      await flush(t);
      await t.tap(find.byIcon(AppIcons.arrowBack).first);
      await flush(t);
      expect(find.text('Home tab'), findsOneWidget);
      await close(t);
    });

    testWidgets('no ticket home needed is kept, and leaves no gap', (t) async {
      final id = (await t.runAsync(() async {
        final id = await make();
        await book(
          id,
          BookingKind.train,
          day(6).add(const Duration(hours: 7)),
          from: 'Jabalpur',
          to: 'Pendra Road',
        );
        return id;
      }))!;
      await open(t, '/travel/trip?id=$id');
      expect(find.text('And coming home?'), findsOneWidget);
      await tap(t, 'leg_book');
      expect(find.text('Home to Jabalpur'), findsOneWidget);
      await tap(t, 'way_home_own');
      router.pop();
      await flush(t);
      expect(find.text('Where will you sleep?'), findsOneWidget);
      router.push('/travel/bookings?trip=$id');
      await flush(t);
      expect(find.byKey(const ValueKey('gap_wayHome')), findsNothing);
      await close(t);
    });

    testWidgets('with no trip it shows how one goes', (t) async {
      await open(t, '/travel');
      expect(find.text('Where\nto next?'), findsOneWidget);
      await tap(t, 'step_where');
      expect(at, '/travel/plan');
      await close(t);
    });

    for (final dark in [false, true]) {
      testWidgets('fits a small phone with big text, dark $dark', (t) async {
        final ids = (await t.runAsync(
          () async => [await make(), await make(inDays: 0), await make()],
        ))!;
        for (final to in [
          '/travel',
          '/travel/trip?id=${ids[0]}',
          '/travel/trip?id=${ids[1]}',
          '/travel/plan/way?id=${ids[0]}&back=1',
          '/travel/plan/guide?id=${ids[0]}&saved=where',
          '/travel/plan/guide?id=${ids[0]}&all=1',
          '/travel/plan/guide?id=${ids[1]}&all=1',
          for (final x in TripDone.values)
            '/travel/plan/done?id=${ids[0]}&what=${x.name}',
        ]) {
          await open(t, to, dark: dark, scale: 2, size: const Size(320, 640));
          final page = find.byType(Scrollable).first;
          for (var i = 0; i < 14; i++) {
            expect(t.takeException(), isNull, reason: to);
            await t.drag(page, const Offset(0, -420), warnIfMissed: false);
            await t.pump(const Duration(milliseconds: 100));
          }
          await close(t);
        }
      });
    }
  });
}
