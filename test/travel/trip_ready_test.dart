import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/actions/open_apps.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/booking_apps.dart';
import 'package:ascent/core/travel/booking_providers.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/travel_pics.dart';
import 'package:ascent/core/travel/trip_checks.dart';
import 'package:ascent/core/travel/trip_facts.dart';
import 'package:ascent/core/travel/trip_plan_service.dart';
import 'package:ascent/core/travel/trip_ready.dart';
import 'package:ascent/core/travel/trip_share.dart';
import 'package:ascent/features/travel/ready/go_screens.dart';
import 'package:ascent/features/travel/ready/lists_screen.dart';
import 'package:ascent/features/travel/ready/ready_screen.dart';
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

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late TripPlanService plans;
  late BookingService booked;
  late TripCheckService checks;
  var now = DateTime(2026, 12, 10, 11);
  DateTime clock() => now;

  setUp(() {
    now = DateTime(2026, 12, 10, 11);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    plans = TripPlanService(db, clock: clock);
    booked = BookingService(db, clock: clock);
    checks = TripCheckService(db, clock: clock);
  });
  tearDown(() => db.close());

  Future<String> make({
    DateTime? start,
    int days = 3,
    List<String> people = const ['Ravi'],
    TripFacts Function(TripFacts)? change,
  }) async {
    final s = start ?? DateTime(2026, 12, 19);
    var f = await FakeScout()
        .scout(amarkantak, from: jabalpur, start: s, days: days)
        .last;
    if (change != null) f = change(f);
    return plans.save(
      to: amarkantak,
      from: jabalpur,
      start: s,
      days: days,
      facts: f,
      people: people,
    );
  }

  Future<String> ticket(
    String trip,
    DateTime at, {
    BookingKind kind = BookingKind.train,
    String from = 'Jabalpur (JBP)',
    BookingStatus status = BookingStatus.confirmed,
  }) async => (await booked.save(
    TicketDraft(
      kind: kind,
      title: 'Narmada Express',
      number: '18233',
      from: from,
      to: 'Pendra Road (PND)',
      start: at,
      startTimed: true,
      status: status,
    ),
    tripId: trip,
  )).id;

  Future<TripCheckRow> one(String trip, String key) async =>
      (await checks.checks(trip)).firstWhere((c) => c.key == key);
  Future<Set<String?>> keys(String trip) async =>
      (await checks.checks(trip)).map((c) => c.key).toSet();

  group('the lists', () {
    test('come from the weather, places and length of this trip', () async {
      final id = await make();
      await checks.ensure(id);
      final k = await keys(id);
      // 9 degrees, rain, falls and temples.
      expect(k, containsAll(['jacket', 'umbrella', 'shoes', 'covered', 'id']));
      expect(k, containsAll(['milk', 'gas', 'checkout', 'even']));
      expect(k, isNot(contains('swim')));
      expect(k, isNot(contains('medicine')));
      expect(k, isNot(contains('plug')));
    });

    test('a beach in the heat packs differently', () async {
      final id = await make(
        change: (f) => f.copyWith(
          places: [
            const NearbyPlace(
              name: 'Palolem',
              lat: 22.68,
              lon: 81.76,
              meters: 900,
              about: 'Beach',
            ),
          ],
          weather: [
            for (var d = 19; d < 22; d++)
              DayWeather(
                day: DateTime(2026, 12, d),
                high: 33,
                low: 22,
                rain: 0,
                sunrise: 400,
                sunset: 1080,
              ),
          ],
        ),
      );
      await checks.ensure(id);
      final k = await keys(id);
      expect(k, containsAll(['swim', 'sun']));
      expect(k, isNot(contains('jacket')));
      expect(k, isNot(contains('umbrella')));
    });

    test('a day out alone stays short', () async {
      final id = await make(days: 1, people: const []);
      await checks.ensure(id);
      final k = await keys(id);
      for (final no in ['milk', 'checkout', 'even', 'clothes', 'keys']) {
        expect(k, isNot(contains(no)), reason: no);
      }
      expect(k.where((x) => x!.startsWith('yes:')), isEmpty);
    });

    test('changing the plan keeps what was done by hand', () async {
      final id = await make();
      await checks.ensure(id);
      await checks.add(id, CheckPhase.bags, 'binoculars');
      await checks.tick((await one(id, 'umbrella')).id, done: true);
      await checks.remove((await one(id, 'shoes')).id);
      final p = (await plans.plan(id))!;
      await plans.setFacts(
        id,
        p.facts.copyWith(
          weather: [
            for (final w in p.facts.weather)
              DayWeather(
                day: w.day,
                high: 24,
                low: 17,
                rain: 0,
                sunrise: w.sunrise,
                sunset: w.sunset,
              ),
          ],
        ),
      );
      await checks.ensure(id);
      final k = await keys(id);
      expect(k, isNot(contains('jacket')), reason: 'warm now');
      expect(k, contains('umbrella'), reason: 'already packed');
      expect(k, isNot(contains('shoes')), reason: 'left out');
      final all = await checks.checks(id);
      expect(all.any((c) => c.title == 'Binoculars'), isTrue);
      // Asking twice adds nothing twice.
      await checks.ensure(id);
      expect((await checks.checks(id)).length, all.length);
    });

    test('daily things open again each morning, others stay done', () async {
      final id = await make();
      await checks.ensure(id);
      now = DateTime(2026, 12, 19, 22);
      await checks.tick((await one(id, 'charge')).id, done: true);
      await checks.tick((await one(id, 'checkin')).id, done: true);
      await checks.ensure(id);
      expect((await one(id, 'charge')).doneAt, isNotNull);
      now = DateTime(2026, 12, 20, 8);
      await checks.ensure(id);
      expect((await one(id, 'charge')).doneAt, isNull);
      expect((await one(id, 'checkin')).doneAt, isNotNull);
    });

    test('a line can be given, taken back, and shared with names', () async {
      final id = await make();
      await checks.ensure(id);
      final ravi = (await plans.plan(
        id,
      ))!.trip.people.firstWhere((x) => !x.isMe);
      await checks.give((await one(id, 'power')).id, ravi.id);
      await checks.tick((await one(id, 'id')).id, done: true);
      final p = (await plans.plan(id))!;
      final text = listShareText(p, await checks.checks(id));
      expect(text, contains('☐ Power bank and charger (Ravi)'));
      expect(text, contains('☑ ID card'));
      await checks.give((await one(id, 'power')).id, null);
      expect((await one(id, 'power')).personId, isNull);
    });
  });

  group('when to leave', () {
    test('the road and time to spare come off the train', () async {
      final id = await make();
      await ticket(id, DateTime(2026, 12, 19, 17, 25));
      final l = leaveBy((await plans.plan(id))!)!;
      expect(l.hub?.code, 'JBP');
      expect(
        l.at,
        DateTime(2026, 12, 19, 17, 25).subtract(Duration(minutes: l.road + 45)),
      );
    });
    test('a ticket from another station only gets an allowance', () async {
      final id = await make();
      await ticket(id, DateTime(2026, 12, 19, 17), from: 'Bhopal (BPL)');
      expect(leaveBy((await plans.plan(id))!)!.hub, isNull);
    });
    test('a ticket home alone does not say when to set out', () async {
      final id = await make();
      await ticket(id, DateTime(2026, 12, 21, 16), from: 'Pendra Road (PND)');
      final p = (await plans.plan(id))!;
      expect(leaveBy(p), isNull);
      expect(ridesOf(p).back, isNotNull);
    });
  });

  group('the evening before', () {
    Future<List<Reminder>> rings() => db.select(db.reminderTable).get();

    test('rings half past eight, moves with the trip, goes with it', () async {
      final id = await make();
      await checks.ensure(id);
      expect(await checks.setNudge(id, on: true), isTrue);
      expect(
        (await rings()).single.scheduledAt,
        DateTime(2026, 12, 18, 20, 30),
      );
      await plans.travel.editTrip(
        id,
        start: Value(DateTime(2026, 12, 25)),
        end: Value(DateTime(2026, 12, 27)),
      );
      await checks.ensure(id);
      expect(
        (await rings()).single.scheduledAt,
        DateTime(2026, 12, 24, 20, 30),
      );
      await plans.travel.deleteTrip(id);
      expect(await rings(), isEmpty);
      expect(await checks.checks(id), isEmpty);
    });

    test('is never set for an evening already gone', () async {
      final id = await make(start: DateTime(2026, 12, 10));
      expect(await checks.setNudge(id, on: true), isFalse);
      expect(await rings(), isEmpty);
    });

    test('not booked yet asks at nine, or next morning when late', () async {
      final id = await make();
      expect(
        await checks.askLater(id, 'the train'),
        DateTime(2026, 12, 10, 21),
      );
      now = DateTime(2026, 12, 10, 22);
      expect(await checks.askLater(id, 'a room'), DateTime(2026, 12, 11, 9));
      expect((await rings()).first.title, 'Book the train for Amarkantak');
    });
  });

  test('the way back searches from there to home', () async {
    final id = await make();
    final p = (await plans.plan(id))!;
    final a = bookingApps(
      BookFor.train,
      place: 'x',
      fromHub: p.facts.station,
      toHub: p.facts.fromStation,
      start: p.days.last,
      end: p.days.last,
      india: true,
    );
    expect(a.first.uri.path, contains('/from/PND/to/JBP/21-12-2026'));
  });

  group('screens', () {
    late ProviderContainer box;
    late _Apps apps;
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
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      box = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPreferencesProvider.overrideWithValue(prefs),
          travelPicsProvider.overrideWithValue(null),
          openAppsProvider.overrideWithValue(apps),
          travelAskAlertsProvider.overrideWithValue(() async => true),
        ],
      );
      addTearDown(box.dispose);
      Widget text(String s) => Scaffold(body: Text(s));
      router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => text('root')),
          GoRoute(
            path: '/travel/add-booking',
            builder: (_, s) =>
                text('add ${s.uri.queryParameters['kind'] ?? ''}'),
          ),
          GoRoute(path: '/travel/booking', builder: (_, _) => text('ticket')),
          GoRoute(
            path: '/travel/plan/:step',
            builder: (_, s) {
              final q = s.uri.queryParameters, id = q['id'] ?? '';
              return switch (s.pathParameters['step']) {
                'ready' => ReadyScreen(id: id),
                'lists' => ListsScreen(id: id, tab: q['tab']),
                'check' => LastCheckScreen(id: id),
                'leave' => LeaveScreen(id: id),
                'booked' => BookedScreen(
                  id: id,
                  what: BookFor.values.byName(q['what']!),
                  app: q['app']!,
                ),
                final x => text('$x'),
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

    Future<String> soon(WidgetTester t, {bool withTrain = false}) async {
      now = DateTime.now();
      final id = (await t.runAsync(
        () => make(start: DateTime(now.year, now.month, now.day + 5)),
      ))!;
      await t.runAsync(() => plans.setWay(id, TripWay.train));
      if (withTrain) {
        await t.runAsync(
          () => ticket(id, DateTime(now.year, now.month, now.day + 5, 17, 25)),
        );
      }
      return id;
    }

    Future<void> tap(WidgetTester t, String key) async {
      final f = find.byKey(ValueKey(key));
      if (f.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          f,
          120,
          scrollable: find.byType(Scrollable).first,
        );
      }
      await t.ensureVisible(f);
      await t.pump();
      await t.tap(f);
      await flush(t);
    }

    testWidgets('one next step, and back from booking it asks', (t) async {
      final id = await soon(t);
      await open(t, '/travel/plan/ready?id=$id');
      expect(find.text('5 days to go'), findsOneWidget);
      expect(find.text('The way there, before seats go'), findsOneWidget);
      await tap(t, 'book_app_0');
      expect(apps.seen.single.host, 'www.confirmtkt.com');
      expect(find.byType(BookedScreen), findsNothing);
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await flush(t);
      expect(find.text('You opened ConfirmTkt for the train.'), findsOneWidget);
      await tap(t, 'booked_later');
      expect(find.byType(BookedScreen), findsNothing);
      final r = await t.runAsync(() => db.select(db.reminderTable).get());
      expect(r, hasLength(1));
      await close(t);
    });

    testWidgets('with the train in, the way back is next', (t) async {
      final id = await soon(t, withTrain: true);
      await open(t, '/travel/plan/ready?id=$id');
      expect(find.text('The way back, before seats go'), findsOneWidget);
      await tap(t, 'book_app_0');
      expect(apps.seen.single.path, contains('/from/PND/to/JBP/'));
      await tap(t, 'ready_leave');
      expect(find.textContaining('Leave by'), findsWidgets);
      expect(find.textContaining('45 min to spare'), findsOneWidget);
      await close(t);
    });

    testWidgets('tick, give and add on the packing list', (t) async {
      final id = await soon(t);
      await open(t, '/travel/plan/lists?id=$id');
      expect(find.text('Nights drop to 9°'), findsOneWidget);
      await tap(t, 'tick_jacket');
      await tap(t, 'give_jacket');
      await tap(t, 'give_jacket');
      await t.enterText(find.byKey(const ValueKey('list_text')), 'kite');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await flush(t);
      final all = (await t.runAsync(() => checks.checks(id)))!;
      final jacket = all.firstWhere((c) => c.key == 'jacket');
      expect(jacket.doneAt, isNotNull);
      final p = (await t.runAsync(() => plans.plan(id)))!;
      expect(
        jacket.personId,
        p.trip.people.firstWhere((x) => x.name == 'Ravi').id,
      );
      expect(all.any((c) => c.title == 'Kite'), isTrue);
      await close(t);
    });

    testWidgets('the last check asks only what is open', (t) async {
      final id = await soon(t);
      await t.runAsync(() async {
        await checks.ensure(id);
        for (final c in await checks.checks(id)) {
          if (!{'id', 'gas'}.contains(c.key)) {
            await checks.tick(c.id, done: true);
          }
        }
      });
      await open(t, '/travel/plan/check?id=$id');
      expect(find.text('Is your ID in the bag?'), findsOneWidget);
      await tap(t, 'check_yes');
      expect(find.text('Gas, taps and switches off?'), findsOneWidget);
      await tap(t, 'check_no');
      expect(find.text('Almost ready'), findsOneWidget);
      await tap(t, 'check_again');
      await tap(t, 'check_yes');
      expect(find.text('You’re ready'), findsOneWidget);
      await close(t);
    });

    for (final dark in [false, true]) {
      testWidgets('small phone, big text, ${dark ? 'dark' : 'light'}', (
        t,
      ) async {
        final id = await soon(t, withTrain: true);
        for (final at in [
          'ready?',
          'lists?',
          'lists?tab=during&',
          'lists?tab=home&',
          'check?',
          'leave?',
          'booked?what=train&app=ConfirmTkt&',
        ]) {
          await open(
            t,
            '/travel/plan/${at}id=$id',
            dark: dark,
            scale: 2,
            size: const Size(320, 640),
          );
          expect(t.takeException(), isNull, reason: at);
          if (at == 'ready?') {
            for (final g in ['Tickets', 'Stay', 'Bags', 'Home']) {
              await tap(t, 'group_$g');
              expect(t.takeException(), isNull, reason: g);
            }
          }
        }
        await close(t);
      });
    }
  });
}
