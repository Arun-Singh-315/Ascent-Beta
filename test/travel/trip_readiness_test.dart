import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/booking_apps.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/trip_checks.dart';
import 'package:ascent/core/travel/trip_facts.dart';
import 'package:ascent/core/travel/trip_plan_service.dart';
import 'package:ascent/features/travel/bill_sheet.dart';
import 'package:ascent/features/travel/journey/trip_journey.dart';
import 'package:ascent/features/travel/journey/trip_readiness.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'trip_fixtures.dart';

void main() {
  late AppDatabase db;
  late TripPlanService plans;
  late TripCheckService checks;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    plans = TripPlanService(db);
    checks = TripCheckService(db);
  });
  tearDown(() => db.close());

  Future<String> makeTrip({required DateTime start, int days = 3}) async {
    final f = await FakeScout()
        .scout(amarkantak, from: jabalpur, start: start, days: days)
        .last;
    final id = await plans.save(
      to: amarkantak,
      from: jabalpur,
      start: start,
      days: days,
      facts: f,
      people: ['Ravi'],
    );
    await plans.setWay(id, TripWay.train);
    return id;
  }

  Future<void> addBooking(
    String tripId,
    BookingKind kind,
    DateTime start, {
    DateTime? end,
    String? from,
    String? to,
    String title = 'Ticket',
  }) => plans.bookings.save(
    TicketDraft(
      kind: kind,
      title: title,
      from: from,
      to: to,
      start: start,
      startTimed: true,
      end: end,
    ),
    tripId: tripId,
  );

  group('computeTripReadiness', () {
    test('tracks progression from missing bookings to 100% ready', () async {
      final start = DateTime(2026, 12, 20);
      final id = await makeTrip(start: start, days: 3);

      // Initially: Basics + Days are done (50%); Book & Ready pending.
      var j = (await readJourney(checks, id, now: DateTime(2026, 12, 10)))!;
      var r = computeTripReadiness(j);
      expect(r.stagesDone[TravelStage.basics], isTrue);
      expect(r.stagesDone[TravelStage.book], isFalse);
      expect(r.stagesDone[TravelStage.days], isTrue);
      expect(r.stagesDone[TravelStage.ready], isFalse);
      expect(r.percent, 50);
      expect(
        r.warnings.map((w) => w.id),
        containsAll(['missing_out', 'missing_return', 'missing_stay']),
      );
      // Winter trip (December) automatically includes warm layers.
      expect(r.checklist.map((c) => c.id), contains('warm_layers'));

      // Add outbound only → return & stay warnings remain.
      await addBooking(
        id,
        BookingKind.train,
        start.add(const Duration(hours: 7)),
        from: 'Jabalpur',
        to: 'Delhi',
      );
      j = (await readJourney(checks, id, now: DateTime(2026, 12, 10)))!;
      r = computeTripReadiness(j);
      expect(r.warnings.map((w) => w.id), ['missing_return', 'missing_stay']);
      expect(r.stagesDone[TravelStage.book], isFalse);

      // Add return + stay → Book stage completes (75%).
      await addBooking(
        id,
        BookingKind.train,
        start.add(const Duration(days: 2, hours: 18)),
        from: 'Delhi',
        to: 'Jabalpur',
      );
      await addBooking(
        id,
        BookingKind.stay,
        start,
        end: start.add(const Duration(days: 2)),
        title: 'Hotel Delhi',
      );
      j = (await readJourney(checks, id, now: DateTime(2026, 12, 10)))!;
      r = computeTripReadiness(j);
      expect(r.stagesDone[TravelStage.book], isTrue);
      expect(r.warnings, isEmpty);
      expect(r.percent, 75);

      // Complete packing/ready checks → 100% ready.
      for (final item in await checks.checks(id)) {
        await checks.tick(item.id, done: true);
      }
      j = (await readJourney(checks, id, now: DateTime(2026, 12, 10)))!;
      r = computeTripReadiness(j);
      expect(r.stagesDone[TravelStage.ready], isTrue);
      expect(r.percent, 100);
      expect(r.isReady, isTrue);
    });

    test('omits warm_layers checklist item in summer', () async {
      final start = DateTime(2026, 6, 10);
      final id = await makeTrip(start: start, days: 2);
      final j = (await readJourney(checks, id, now: DateTime(2026, 6, 1)))!;
      final r = computeTripReadiness(j);
      expect(r.checklist.map((c) => c.id), isNot(contains('warm_layers')));
      expect(r.checklist.map((c) => c.id), contains('id_proof'));
    });
  });

  test('BookFor.events includes BookMyShow', () {
    final apps = bookingApps(
      BookFor.events,
      place: 'Delhi',
      start: DateTime(2026, 12, 20),
      end: DateTime(2026, 12, 22),
      india: true,
    );
    expect(apps.map((a) => a.name), contains('BookMyShow'));
  });

  group('extractReceiptAmount', () {
    test('picks Grand Total and ignores subtotal/GST', () {
      const receipt = '''
Cafe Delhi Heights
Subtotal      Rs. 1,400.00
CGST 2.5%     Rs. 35.00
SGST 2.5%     Rs. 35.00
Grand Total   ₹1,470.00
''';
      expect(extractReceiptAmount(receipt), 1470.0);
    });

    test('falls back to largest currency amount when no total label', () {
      const receipt = '''
Cab fare Rs 220
Waiting Rs 40
Paid INR 260
''';
      expect(extractReceiptAmount(receipt), 260.0);
    });

    test('returns null for text with no amounts', () {
      expect(extractReceiptAmount('Thank you for visiting!'), isNull);
    });
  });
}
