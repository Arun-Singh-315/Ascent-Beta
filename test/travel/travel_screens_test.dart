import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/features/feature_registry.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/here_locator.dart';
import 'package:ascent/core/travel/travel_providers.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/travel_split.dart';
import 'package:ascent/features/travel/bill_sheet.dart';
import 'package:ascent/core/travel/travel_story.dart';
import 'package:ascent/features/travel/trip_sheet.dart';
import 'package:ascent/features/travel/trip_summary.dart';
import 'package:ascent/features/travel/trip_screen.dart';
import 'package:ascent/features/travel/visit_sheet.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeHere implements HereLocator {
  _FakeHere(this.result);
  HereResult result;
  @override
  Future<HereResult> locate() async => result;
  @override
  Future<List<PlaceGuess>> name(LocationFix fix) async => result.guesses;
}

const _found = HereResult(
  fix: LocationFix(15.6, 73.73),
  guesses: [
    PlaceGuess('Thalassa', area: 'Small Vagator, Goa', kind: 'food'),
    PlaceGuess('Small Vagator', area: 'Goa'),
  ],
  weather: '27°, clear sky',
);

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUpAll(() async {
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  late AppDatabase db;
  late ProviderContainer container;
  late TravelService travel;
  late _FakeHere here;
  var ready = false;

  Future<void> setUpWith({bool travelOn = true}) async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({
      unlockedFeaturesKey: [
        AscentFeature.things.name,
        if (travelOn) AscentFeature.travel.name,
      ],
    });
    final prefs = await SharedPreferences.getInstance();
    here = _FakeHere(_found);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(prefs),
        hereLocatorProvider.overrideWithValue(here),
      ],
    );
    travel = TravelService(db);
    ready = true;
  }

  Future<void> tearDownAll(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  tearDown(() async {
    if (!ready) return;
    ready = false;
    container.dispose();
    await db.close();
  });

  Future<void> flush(WidgetTester t) async {
    for (var i = 0; i < 8; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump(const Duration(milliseconds: 120));
    }
  }

  Widget app(Widget home, {bool dark = false, double scale = 1}) =>
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: dark ? AscentTheme.dark() : AscentTheme.light(),
          builder: (context, c) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: c!,
          ),
          home: home,
        ),
      );

  Widget opener(void Function(BuildContext) open) => Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => open(context),
          child: const Text('go'),
        ),
      ),
    ),
  );

  testWidgets('new trip: name, length, people with diets, then Start', (
    t,
  ) async {
    await setUpWith();
    // A real router, so Start can open the new trip's page.
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => opener(showTripSheet)),
        GoRoute(
          path: '/travel/trip',
          builder: (_, st) => const Scaffold(body: Text('trip page')),
        ),
      ],
    );
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: AscentTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await t.tap(find.text('go'));
    await flush(t);
    expect(find.text('Step 1 of 4'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('trip_name')), 'Goa');
    await t.tap(find.byKey(const ValueKey('trip_days_5')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('step_flow_next')));
    await flush(t);
    await t.enterText(find.byKey(const ValueKey('trip_person')), 'Asha, Ravi');
    await t.tap(find.byKey(const ValueKey('trip_person_add')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('trip_diet_Asha_veg')));
    await t.tap(find.byKey(const ValueKey('trip_drinks_Ravi')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('step_flow_next')));
    await flush(t);
    await t.tap(find.byKey(const ValueKey('trip_budget_25000')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('step_flow_next')));
    await flush(t);
    expect(find.text('Start trip'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('step_flow_next')));
    await flush(t);
    expect(find.text('trip page'), findsOneWidget);
    final trip = (await t.runAsync(() => travel.trips()))!.single;
    expect(trip.trip.name, 'Goa');
    expect(trip.trip.budget, 25000);
    expect(trip.nights, 4);
    expect(trip.people.map((p) => p.name), ['You', 'Asha', 'Ravi']);
    expect(Diet.from(trip.people[1].diet), Diet.veg);
    expect(trip.people[2].drinks, isTrue);
    await tearDownAll(t);
  });

  testWidgets('a renamed place shows its new name at once', (t) async {
    await setUpWith();
    here.result = const HereResult(problem: HereProblem.permissionDenied);
    await t.pumpWidget(app(opener(showHereSheet)));
    await t.tap(find.text('go'));
    await flush(t);
    await t.tap(find.byKey(const ValueKey('place_name_it')));
    await flush(t);
    await t.enterText(
      find.byKey(const ValueKey('place_rename_field')),
      'Cafe Mondegar',
    );
    await t.tap(find.byKey(const ValueKey('place_rename_save')));
    await flush(t);
    expect(find.text('Cafe Mondegar'), findsOneWidget);
    await tearDownAll(t);
  });

  testWidgets('a place opens as a story: Back / Next through its cards', (
    t,
  ) async {
    await setUpWith();
    final id = (await t.runAsync(
      () => travel.addVisit(name: 'Fort Aguada', area: 'Candolim'),
    ))!;
    await t.pumpWidget(app(opener((c) => showVisitSheet(c, id))));
    await t.tap(find.text('go'));
    await flush(t);
    expect(find.text('Fort Aguada'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('place_next')));
    await flush(t);
    expect(find.byKey(const ValueKey('visit_write_note')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('visit_write_note')));
    await flush(t);
    await t.enterText(
      find.byKey(const ValueKey('visit_note')),
      'Sunset from the walls',
    );
    await t.tap(find.byKey(const ValueKey('visit_note_save')));
    await flush(t);
    expect(
      (await t.runAsync(() => travel.visit(id)))!.note,
      'Sunset from the walls',
    );
    await t.tap(find.byKey(const ValueKey('place_back')));
    await flush(t);
    expect(find.byKey(const ValueKey('visit_add_bill')), findsOneWidget);
    await tearDownAll(t);
  });

  testWidgets('the trip suggests its next step and ends with a summary', (
    t,
  ) async {
    await setUpWith();
    final id = (await t.runAsync(() async {
      final now = DateTime.now();
      final id = await travel.createTrip(
        name: 'Goa',
        start: now.subtract(const Duration(days: 1)),
        end: now.add(const Duration(days: 1)),
        people: ['Ravi'],
      );
      await travel.addVisit(name: 'Thalassa', kind: 'food');
      return id;
    }))!;
    await t.pumpWidget(app(TripScreen(id: id)));
    await flush(t);
    expect(find.text('Add the bill for Thalassa'), findsOneWidget);
    final view = (await t.runAsync(() => travel.trip(id)))!;
    expect(nextTripStep(view, DateTime.now())?.kind, NextStepKind.addBill);
    await t.pumpWidget(app(opener((c) => showTripSummary(c, view))));
    await t.tap(find.text('go'));
    await flush(t);
    expect(find.byKey(const ValueKey('summary_title')), findsOneWidget);
    expect(tripSummaryText(view), contains('Thalassa'));
    await tearDownAll(t);
  });

  for (final dark in [false, true]) {
    testWidgets('new Travel screens fit 320 px at 2x text '
        '(${dark ? 'dark' : 'light'})', (t) async {
      await setUpWith();
      t.view.physicalSize = const Size(320, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final (id, visit) = (await t.runAsync(() async {
        final id = await travel.createTrip(
          name: 'A long weekend in North Goa with everyone',
          party: const [
            PersonDraft('Asha', diet: Diet.veg),
            PersonDraft('Ravi', diet: Diet.nonveg, drinks: true),
          ],
          budget: 20000,
        );
        final v = await travel.addVisit(
          name: 'Thalassa Greek taverna by the cliff',
          area: 'Small Vagator, Anjuna, North Goa',
          kind: 'food',
        );
        await travel.addBill(
          tripId: id,
          visitId: v,
          title: 'Dinner',
          amount: 4321.5,
          vegPart: 1200,
        );
        return (id, v);
      }))!;
      for (final tab in TripTab.values) {
        await t.pumpWidget(
          app(
            TripScreen(id: id, tab: tab),
            dark: dark,
            scale: 2,
          ),
        );
        await flush(t);
        expect(t.takeException(), isNull, reason: tab.name);
        await t.pumpWidget(const SizedBox());
      }
      await t.pumpWidget(
        app(opener((c) => showVisitSheet(c, visit)), dark: dark, scale: 2),
      );
      await t.tap(find.text('go'));
      await flush(t);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(
        app(
          opener((c) => showBillSheet(c, tripId: id, visitId: visit)),
          dark: dark,
          scale: 2,
        ),
      );
      await t.tap(find.text('go'));
      await flush(t);
      await t.enterText(find.byKey(const ValueKey('bill_amount')), '900');
      await t.tap(find.byKey(const ValueKey('step_flow_next')));
      await flush(t);
      expect(t.takeException(), isNull);
      await tearDownAll(t);
    });
  }
}
