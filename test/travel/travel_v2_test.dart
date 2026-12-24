import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/travel/booking_providers.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/travel_providers.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/features/travel/v2/place_info_screen.dart';
import 'package:ascent/features/travel/v2/travel_v2_widgets.dart';
import 'package:ascent/features/travel/v2/trip_basics_v2_screen.dart';
import 'package:ascent/features/travel/v2/trip_bookings_v2_screen.dart';

void main() {
  group('Travel v2 helpers', () {
    test('haversineKm and formatKmShort compute stay-to-stop distance', () {
      final km = haversineKm(28.6129, 77.2295, 28.5245, 77.1855);
      expect(km, inInclusiveRange(10.0, 12.0));
      expect(formatKmShort(0.45), '450 m');
      expect(formatKmShort(km), endsWith(' km'));
    });
  });

  group('Travel v2 screens & Drift wiring', () {
    late AppDatabase db;
    late TravelService travel;

    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      travel = TravelService(db);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> flushAndClose(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    }

    Widget wrap(Widget child) => ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        travelServiceProvider.overrideWithValue(travel),
        tripBookingsProvider.overrideWith(
          (ref, tripId) async => const <BookingView>[],
        ),
      ],
      child: MaterialApp(home: child),
    );

    testWidgets('Basics 1 of 4 uses calendar and Netflix-style inline crew', (
      t,
    ) async {
      await t.pumpWidget(wrap(const TripBasicsV2Screen(initialName: 'Delhi')));
      await t.pumpAndSettle();

      expect(find.text('1 of 4'), findsOneWidget);
      expect(find.text('2 days'), findsNothing);
      expect(find.text('4 days'), findsNothing);
      expect(find.text('6 days'), findsNothing);

      await t.tap(find.byKey(const ValueKey('basics_next_crew')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('basics_add_friend_tile')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('basics_friend_name_input')),
        'Aarav',
      );
      await t.tap(find.byKey(const ValueKey('basics_friend_save')));
      await t.pumpAndSettle();
      expect(find.text('Aarav'), findsOneWidget);
      await flushAndClose(t);
    });

    testWidgets(
      'Bookings 2 of 4 shows requirements & full-page Where to book',
      (t) async {
        final id = (await t.runAsync(
          () => travel.createTrip(
            name: 'Delhi',
            start: DateTime(2027, 1, 17),
            end: DateTime(2027, 1, 19),
            people: ['Ravi'],
          ),
        ))!;
        await t.pumpWidget(wrap(TripBookingsV2Screen(tripId: id)));
        await t.pump(const Duration(milliseconds: 300));
        await t.pump();

        expect(find.text('2 of 4'), findsOneWidget);
        expect(find.text('Bookings'), findsOneWidget);
        expect(find.text('Outbound journey'), findsOneWidget);
        expect(find.text('Return journey'), findsOneWidget);
        expect(find.text('Stay · 2 nights'), findsOneWidget);

        await t.tap(find.text('Outbound journey'));
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('booking_slot_book_now')),
          findsOneWidget,
        );
        await t.tap(find.byKey(const ValueKey('booking_slot_book_now')));
        await t.pumpAndSettle();
        expect(find.byType(WhereToBookScreen), findsOneWidget);
        expect(find.text('App'), findsWidgets);
        expect(find.text('Web'), findsWidgets);
        await flushAndClose(t);
      },
    );

    testWidgets('Quick add bill splits live and writes expense + shares', (
      t,
    ) async {
      final id = (await t.runAsync(
        () => travel.createTrip(
          name: 'Goa',
          start: DateTime(2027, 2, 1),
          end: DateTime(2027, 2, 3),
          people: ['Ravi', 'Meera'],
        ),
      ))!;
      final view = (await t.runAsync(() => travel.trip(id)))!;
      await t.pumpWidget(
        wrap(Scaffold(body: TravelV2QuickAddBill(trip: view))),
      );
      await t.pumpAndSettle();

      await t.enterText(
        find.byKey(const ValueKey('trip_quick_bill_amount')),
        '900',
      );
      await t.enterText(
        find.byKey(const ValueKey('trip_quick_bill_title')),
        'Cab to station',
      );
      await t.pumpAndSettle();
      expect(find.textContaining('300'), findsWidgets);

      await t.tap(find.byKey(const ValueKey('trip_quick_bill_save')));
      await t.pump(const Duration(milliseconds: 300));

      final expenses = await t.runAsync(
        () => db.select(db.tripExpenseTable).get(),
      );
      final shares = await t.runAsync(
        () => db.select(db.tripShareTable).get(),
      );
      expect(expenses, hasLength(1));
      expect(expenses!.single.title, 'Cab to station');
      expect(expenses.single.amount, 900);
      expect(shares, hasLength(3));
      await flushAndClose(t);
    });

    testWidgets('PlaceInfoScreen shows stay distance and offline fallback', (
      t,
    ) async {
      await t.pumpWidget(
        wrap(
          const PlaceInfoScreen(
            name: 'India Gate',
            city: 'Delhi',
            about: 'War memorial along Kartavya Path.',
            lat: 28.6129,
            lon: 77.2295,
            anchorName: 'Taj Palace',
            anchorLat: 28.5950,
            anchorLon: 77.1707,
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('India Gate'), findsWidgets);
      expect(find.textContaining('Taj Palace'), findsOneWidget);
      expect(find.textContaining('km'), findsWidgets);
      expect(find.text('War memorial along Kartavya Path.'), findsOneWidget);
      await flushAndClose(t);
    });
  });
}
