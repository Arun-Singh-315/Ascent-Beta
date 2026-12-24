import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/actions/open_apps.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/travel_pics.dart';
import 'package:ascent/core/travel/trip_draft.dart';
import 'package:ascent/core/travel/trip_plan_service.dart';
import 'package:ascent/core/travel/trip_scout.dart';
import 'package:ascent/core/travel/trip_share.dart';
import 'package:ascent/core/travel/trip_talk.dart';
import 'package:ascent/features/travel/plan/cover_screen.dart';
import 'package:ascent/features/travel/journey/trip_done.dart';
import 'package:ascent/shared/icons/app_icons.dart';
import 'package:ascent/features/travel/journey/trip_guide.dart';
import 'package:ascent/features/travel/journey/trip_journey.dart' show TripStep;
import 'package:ascent/features/travel/plan/days_screen.dart';
import 'package:ascent/features/travel/plan/places_screen.dart';
import 'package:ascent/features/travel/plan/plan_steps.dart';
import 'package:ascent/features/travel/plan/search_screen.dart';
import 'package:ascent/features/travel/plan/ticket_screen.dart';
import 'package:ascent/features/travel/plan/trip_chat_screen.dart';
import 'package:ascent/features/travel/travel_screen.dart';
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

class _Files extends TripFiles {
  final made = <String>[], sent = <String>[];
  bool fails = false;
  @override
  Future<String?> pdf(String name, List<PdfBlock> blocks) async {
    if (fails) return null;
    made.add(name);
    return '/tmp/$name.pdf';
  }

  @override
  Future<void> send(String path, {String? text}) async => sent.add(path);
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  late AppDatabase db;
  late ProviderContainer box;
  late FakeScout scout;
  late _Apps apps;
  late _Files files;
  late GoRouter router;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    scout = FakeScout();
    apps = _Apps();
    files = _Files();
    box = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(
          await SharedPreferences.getInstance(),
        ),
        tripScoutProvider.overrideWithValue(scout),
        travelPicsProvider.overrideWithValue(null),
        tripFilesProvider.overrideWithValue(files),
        openAppsProvider.overrideWithValue(apps),
        tripTalkProvider.overrideWith(
          (ref) async => TripTalk(ref.watch(tripPlanServiceProvider), scout),
        ),
      ],
    );
  });
  tearDown(() async {
    box.dispose();
    await db.close();
  });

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
    Widget text(String s) => Scaffold(body: Text(s));
    router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (_, _) => text('root')),
        GoRoute(path: '/home', builder: (_, _) => text('home')),
        GoRoute(path: '/travel', builder: (_, _) => const TravelScreen()),
        GoRoute(path: '/travel/trip', builder: (_, _) => text('the trip')),
        GoRoute(path: '/travel/bookings', builder: (_, _) => text('bookings')),
        GoRoute(path: '/travel/add-booking', builder: (_, _) => text('add')),
        GoRoute(
          path: '/travel/plan',
          builder: (_, s) => TripSearchScreen(
            weekend: s.uri.queryParameters['weekend'] == '1',
          ),
        ),
        GoRoute(
          path: '/travel/plan/:step',
          builder: (_, s) {
            final q = s.uri.queryParameters, id = q['id'] ?? '';
            return switch (s.pathParameters['step']) {
              'cover' => const TripCoverScreen(),
              'chat' => TripChatScreen(id: id),
              'way' => WayScreen(id: id),
              'stay' => StayScreen(id: id),
              'places' => PlacesScreen(id: id, back: q['back'] == '1'),
              'place' => PlaceScreen(id: id, name: q['name']!),
              'ticket' => TicketScreen(id: id),
              'share' => TripShareScreen(id: id),
              'done' => TripDoneScreen(
                id: id,
                what: TripDone.values.byName(q['what']!),
              ),
              'guide' => TripGuideScreen(
                id: id,
                saved: TripStep.values.asNameMap()[q['saved']],
              ),
              _ => DaysScreen(id: id),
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
    await t.pump(const Duration(seconds: 5));
  }

  Future<void> down(WidgetTester t, String key) => t.scrollUntilVisible(
    find.byKey(ValueKey(key)),
    120,
    scrollable: find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .last,
  );

  Future<String> make(WidgetTester t, {int inDays = 5}) async {
    final n = DateTime.now();
    final start = DateTime(n.year, n.month, n.day + inDays);
    return (await t.runAsync(() async {
      final f = await scout
          .scout(amarkantak, from: jabalpur, start: start, days: 3)
          .last;
      return box
          .read(tripPlanServiceProvider)
          .save(
            to: amarkantak,
            from: jabalpur,
            start: start,
            days: 3,
            facts: f,
            people: ['Ravi'],
          );
    }))!;
  }

  Future<TripPlan> plan(WidgetTester t, String id) async =>
      (await t.runAsync(() => box.read(tripPlanServiceProvider).plan(id)))!;

  testWidgets('This weekend offers places near where trips start', (t) async {
    await t.runAsync(
      () => rememberTravelHome(box.read(sharedPreferencesProvider), jabalpur),
    );
    await open(t, '/travel/plan?weekend=1');
    expect(find.text('Amarkantak'), findsOneWidget);
    await close(t);
  });

  testWidgets('from a line typed to a trip kept', (t) async {
    await open(t, '/travel');
    expect(
      find.byKey(const ValueKey('travel_empty_hero_card')),
      findsOneWidget,
    );
    expect(find.text("Let's plan your\nfirst trip"), findsOneWidget);
    await open(t, '/travel/plan');
    final box0 = t.state(find.byType(EditableText));
    await t.enterText(
      find.byKey(const ValueKey('place_text')),
      'amarkantak with ravi for 3 days',
    );
    await t.pump(const Duration(milliseconds: 600));
    await flush(t);
    expect(find.byKey(const ValueKey('place_heard')), findsOneWidget);
    // The field must be the same one, or the keyboard drops a letter.
    expect(t.state(find.byType(EditableText)), same(box0));
    await t.tap(find.byKey(const ValueKey('place_0')));
    await flush(t);
    expect(find.text('Three days in Amarkantak'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('cover_go')));
    await flush(t);
    final trips = await t.runAsync(() => db.select(db.tripPlanTable).get());
    expect(trips, hasLength(1));
    expect((await plan(t, trips!.single.id)).stops, isNotEmpty);
    // Saved, and no homework: the tickets and the room are asked later, in
    // one reminder.
    expect(find.text('Amarkantak is saved'), findsOneWidget);
    expect(find.textContaining('I’ll ask about getting there'), findsOneWidget);
    final asks = await t.runAsync(() => db.select(db.reminderTable).get());
    expect(asks!.where((r) => r.title.startsWith('Amarkantak:')), hasLength(1));
    // Back goes Home, not to the search again.
    expect(find.byIcon(AppIcons.arrowBack), findsNothing);
    // Or sort it now.
    await t.tap(find.byKey(const ValueKey('done_next')));
    await flush(t);
    expect(find.byType(TripGuideScreen), findsOneWidget);
    await close(t);
  });

  testWidgets('no signal says so and keeps the line', (t) async {
    scout.offline = true;
    await open(t, '/travel/plan');
    await t.enterText(find.byKey(const ValueKey('place_text')), 'amarkantak');
    await t.pump(const Duration(milliseconds: 600));
    await flush(t);
    expect(find.textContaining('connection'), findsOneWidget);
    expect(find.text('amarkantak'), findsOneWidget);
    await close(t);
  });

  testWidgets('keeping and leaving places, then the days', (t) async {
    final id = await make(t);
    final before = (await plan(t, id)).stops.length;
    await open(t, '/travel/plan/places?id=$id');
    await t.tap(find.bySemanticsLabel('Leave Narmada temple out'));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('places_done')));
    await flush(t);
    final p = await plan(t, id);
    expect(p.stops, hasLength(before - 1));
    expect(find.byType(DaysScreen), findsOneWidget);
    await close(t);
  });

  testWidgets('the way and the stay change from the plan and come back', (
    t,
  ) async {
    final id = await make(t);
    await open(t, '/travel/plan/days?id=$id');
    for (final (row, page, done) in [
      ('days_way', WayScreen, 'way_next'),
      ('days_stay', StayScreen, 'stay_next'),
      ('days_add', PlacesScreen, 'places_done'),
    ]) {
      await down(t, row);
      await t.ensureVisible(find.byKey(ValueKey(row)));
      await t.pump();
      await t.tap(find.byKey(ValueKey(row)));
      await flush(t);
      expect(find.byType(page), findsOneWidget);
      await t.tap(find.byKey(ValueKey(done)));
      await flush(t);
      expect(find.byType(page), findsNothing);
      expect(find.byType(DaysScreen), findsOneWidget);
    }
    await close(t);
  });

  testWidgets('hold and drag reorders a day and times follow', (t) async {
    final id = await make(t);
    await open(t, '/travel/plan/days?id=$id');
    var p = await plan(t, id);
    final at = p.days.indexWhere((d) => p.on(d).length > 1);
    await t.tap(find.byKey(ValueKey('day_$at')));
    await flush(t);
    final first = p.on(p.days[at]).first, last = p.on(p.days[at]).last;
    final g = await t.startGesture(t.getCenter(find.text(last.name)));
    await t.pump(const Duration(milliseconds: 700));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(0, -40));
      await t.pump(const Duration(milliseconds: 30));
    }
    await g.up();
    await flush(t);
    p = await plan(t, id);
    final day = p.on(p.days[at]);
    expect(day.first.id, last.id);
    expect(day.indexWhere((s) => s.id == first.id), greaterThan(0));
    for (var i = 1; i < day.length; i++) {
      expect(day[i].startMin, greaterThan(day[i - 1].startMin!));
    }
    await close(t);
  });

  testWidgets('a stop moves to another day from its menu', (t) async {
    final id = await make(t);
    await open(t, '/travel/plan/days?id=$id');
    var p = await plan(t, id);
    final at = p.days.indexWhere((d) => p.on(d).isNotEmpty);
    final s = p.on(p.days[at]).first;
    await t.tap(find.byTooltip('Move or leave out ${s.name}'));
    await flush(t);
    await t.tap(find.textContaining('Move to').last);
    await flush(t);
    p = await plan(t, id);
    expect(p.stops.singleWhere((x) => x.id == s.id).day, isNot(p.days[at]));
    await close(t);
  });

  testWidgets('one place: what it is, keep or leave', (t) async {
    final id = await make(t);
    await open(t, '/travel/plan/place?id=$id&name=Kapildhara%20Falls');
    expect(find.textContaining('deep gorge'), findsOneWidget);
    expect(find.textContaining('slippery'), findsOneWidget);
    await t.tap(find.text('Open in Maps'));
    await flush(t);
    expect('${apps.seen.single}', contains('Kapildhara'));
    if (find.text('Leave it out').evaluate().isNotEmpty) {
      await t.tap(find.text('Leave it out'));
      await flush(t);
      expect(
        (await plan(t, id)).stops.map((s) => s.name),
        isNot(contains('Kapildhara Falls')),
      );
    }
    await close(t);
  });

  testWidgets('the plan goes out as a PDF, or says why not', (t) async {
    final id = await make(t);
    await open(t, '/travel/plan/ticket?id=$id');
    expect(find.text('TO BOOK'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ticket_share')));
    await flush(t);
    await t.tap(find.byKey(const ValueKey('share_pdf')));
    await flush(t);
    expect(files.sent, ['/tmp/Amarkantak plan.pdf']);
    files.fails = true;
    await t.tap(find.byKey(const ValueKey('share_pdf')));
    await flush(t);
    expect(find.textContaining('couldn’t be made'), findsOneWidget);
    await close(t);
  });

  testWidgets('talking changes the plan', (t) async {
    final id = await make(t);
    await open(t, '/travel/plan/chat?id=$id');
    await t.tap(find.text('Slow, with free afternoons'));
    await flush(t);
    expect(find.textContaining('Slow days it is'), findsOneWidget);
    await t.enterText(
      find.byKey(const ValueKey('chat_text')),
      'make it 4 days',
    );
    await t.tap(find.byKey(const ValueKey('place_go')));
    await flush(t);
    expect((await plan(t, id)).dayCount, 4);
    await close(t);
  });

  for (final (name, size, scale, dark) in [
    ('light', const Size(390, 844), 1.0, false),
    ('dark', const Size(390, 844), 1.0, true),
    ('narrow with double text', const Size(320, 640), 2.0, false),
  ]) {
    testWidgets('every planning screen fits: $name', (t) async {
      final id = await make(t);
      for (final at in [
        '/travel',
        '/travel/plan',
        for (final s in [
          'chat', 'way', 'stay', 'places', 'days', 'ticket', 'share', //
        ])
          '/travel/plan/$s?id=$id',
        '/travel/plan/place?id=$id&name=Kapildhara%20Falls',
      ]) {
        await open(t, at, size: size, scale: scale, dark: dark);
        expect(t.takeException(), isNull, reason: at);
        for (var i = 0; i < 4; i++) {
          final list = find.byType(Scrollable).hitTestable();
          if (list.evaluate().isEmpty) break;
          await t.drag(list.last, const Offset(0, -300), warnIfMissed: false);
          await t.pump(const Duration(milliseconds: 300));
        }
        expect(t.takeException(), isNull, reason: '$at scrolled');
        await close(t);
      }
    });
  }
}
