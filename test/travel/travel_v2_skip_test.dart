import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/providers/database_provider.dart';
import 'package:ascent/core/travel/booking_providers.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/travel_providers.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/trip_checks.dart';
import 'package:ascent/core/travel/trip_ready.dart';
import 'package:ascent/features/travel/v2/trip_bookings_v2_screen.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TravelService travel;
  late TripCheckService checks;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    travel = TravelService(db);
    checks = TripCheckService(db);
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
      tripCheckServiceProvider.overrideWithValue(checks),
      tripBookingsProvider.overrideWith(
        (ref, tripId) async => const <BookingView>[],
      ),
    ],
    child: MaterialApp(home: child),
  );

  testWidgets(
    'Skip persists and advances Outbound -> Return -> Stay with exit',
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

      // Even with 0 booked, forward exit to Days & places is ALWAYS visible!
      expect(
        find.byKey(const ValueKey('bookings_v2_skip_to_days')),
        findsOneWidget,
      );

      // Start queue -> Outbound -> Skip persists 'later' & advances to Return.
      await t.tap(find.byKey(const ValueKey('bookings_v2_start_queue')));
      await t.pumpAndSettle();
      expect(find.text('Outbound journey'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('booking_slot_skip_bottom')));
      await t.pumpAndSettle();
      expect(find.text('Return journey'), findsOneWidget);

      // Skip Return -> advances to Stay.
      await t.tap(find.byKey(const ValueKey('booking_slot_skip_top')));
      await t.pumpAndSettle();
      expect(find.text('Hotel or stay'), findsOneWidget);

      // Mark Stay "Not needed" -> persists 'own' & returns cleanly to Bookings.
      await t.tap(find.byKey(const ValueKey('booking_slot_not_needed')));
      await t.pumpAndSettle();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      expect(find.text('Bookings'), findsOneWidget);

      final saved = await t.runAsync(() => checks.watchChoices(id).first);
      expect(saved![TripLeg.go], LegChoice.later);
      expect(saved[TripLeg.back], LegChoice.later);
      expect(saved[TripLeg.stay], LegChoice.own);
      await flushAndClose(t);
    },
  );

  test('flexible dates keep Stay visible in TripBookingStatus', () async {
    final id = await travel.createTrip(name: 'Goa');
    final view = (await travel.trip(id))!;
    final status = TripBookingStatus.of(view, const []);
    expect(status.needsStay, isTrue);
    expect(status.requiredTotal, 3);
  });
}
