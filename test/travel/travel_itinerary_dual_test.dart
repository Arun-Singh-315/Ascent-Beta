import 'package:ascent/app/theme/app_theme.dart';
import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/providers/settings_provider.dart';
import 'package:ascent/core/travel/itinerary_parser.dart';
import 'package:ascent/core/travel/travel_providers.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/trip_itinerary.dart';
import 'package:ascent/features/travel/redesign/trip_local_plan_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WhatsApp / text itinerary parser', () {
    test(
      'strips WhatsApp sender prefix, aligns days, extracts time & venue',
      () {
        const sample = '''
[18/12, 9:10 am] Alex: Day 1 (18 Dec):
11:00 AM - Haldi at Taj Palace
5pm - Barat assembly
[18/12, 9:12 am] Alex: 8:30 PM - Dinner & DJ @ Courtyard

Day 2 (19 Dec):
• 10:00 AM - Breakfast
• 18:30 Leave for airport
''';
        final items = parseItineraryText(
          sample,
          tripStart: DateTime(2026, 12, 18),
        );
        expect(items.length, 5);

        expect(items[0].title, 'Haldi at Taj Palace');
        expect(items[0].venue, 'Taj Palace');
        expect(items[0].timed, isTrue);
        expect(items[0].at, DateTime(2026, 12, 18, 11, 0));

        expect(items[1].title, 'Barat assembly');
        expect(items[1].at, DateTime(2026, 12, 18, 17, 0));

        expect(items[2].title, 'Dinner & DJ @ Courtyard');
        expect(items[2].venue, 'Courtyard');
        expect(items[2].at, DateTime(2026, 12, 18, 20, 30));

        expect(items[3].title, 'Breakfast');
        expect(items[3].at, DateTime(2026, 12, 19, 10, 0));

        expect(items[4].title, 'Leave for airport');
        expect(items[4].at, DateTime(2026, 12, 19, 18, 30));
      },
    );

    test(
      'flags duplicates unselected so re-importing only appends new items',
      () {
        final items = parseItineraryText(
          'Haldi at Taj Palace\nSangeet night\nSangeet night',
          existingTitles: const ['Haldi at Taj Palace'],
        );
        expect(items.length, 3);
        expect(items[0].isDuplicate, isTrue);
        expect(items[0].selected, isFalse);
        expect(items[1].isDuplicate, isFalse);
        expect(items[1].selected, isTrue);
        expect(items[2].isDuplicate, isTrue);
        expect(items[2].selected, isFalse);
      },
    );

    test('TripEventItem round-trips source, GPS coords & loggedAt safely', () {
      final e = TripEventItem(
        id: 'gps1',
        title: 'Connaught Place',
        source: 'gps',
        lat: 28.6315,
        lon: 77.2167,
        loggedAt: DateTime(2026, 12, 18, 16, 15),
        done: true,
      );
      final restored = TripEventItem.fromJson(e.toJson());
      expect(restored.isGpsLog, isTrue);
      expect(restored.lat, 28.6315);
      expect(restored.lon, 77.2167);
      expect(restored.loggedAt, DateTime(2026, 12, 18, 16, 15));
    });
  });

  group('Dual itinerary live-only gating & 320px @ 2.0x layout', () {
    late AppDatabase db;
    late TravelService travel;
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      travel = TravelService(db);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> pumpPlan(WidgetTester tester, String tripId) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            databaseProvider.overrideWithValue(db),
            travelServiceProvider.overrideWithValue(travel),
          ],
          child: MaterialApp(
            theme: AscentTheme.light(),
            builder: (context, widget) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2.0)),
              child: widget!,
            ),
            home: TripLocalPlanScreen(tripId: tripId),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('hides Visited & GPS before Start trip, reveals once Live', (
      tester,
    ) async {
      final tripId = await travel.createTrip(
        name: 'Winter summit',
        start: DateTime(2026, 12, 18),
        end: DateTime(2026, 12, 19),
      );
      final store = TripItineraryStore(prefs);
      await store.save(
        TripItinerary(tripId: tripId, purpose: TripPurpose.wedding),
      );

      // Before Start trip: Import shown, NO Visited tab / NO GPS button!
      await pumpPlan(tester, tripId);
      expect(find.text('Import'), findsOneWidget);
      expect(find.text('Visited (0)'), findsNothing);
      expect(find.byKey(const ValueKey('plan_gps_here_btn')), findsNothing);

      // Once user taps Start trip (startedAt != null): Visited tab + GPS appear!
      await store.save(
        TripItinerary(
          tripId: tripId,
          purpose: TripPurpose.wedding,
          startedAt: DateTime(2026, 12, 18, 8, 0),
        ),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await pumpPlan(tester, tripId);
      expect(find.text('Visited (0)'), findsOneWidget);
      await tester.tap(find.text('Visited (0)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('plan_gps_here_btn')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
