import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/travel_split.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test(
    'ticket of ₹20,000 with half share writes only ₹10,000 to Money',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final travel = TravelService(db);
      final bookings = BookingService(db);

      final tripId = await travel.createTrip(
        name: 'Goa',
        start: DateTime(2026, 12, 30),
        end: DateTime(2027, 1, 2),
        people: const ['Ravi'],
      );
      await bookings.save(
        TicketDraft(
          kind: BookingKind.flight,
          title: 'IndiGo 6E-123',
          from: 'Delhi',
          to: 'Goa',
          start: DateTime(2026, 12, 30, 9, 0),
          startTimed: true,
          price: 20000,
          seats: const [
            TicketSeat(name: 'Arun'),
            TicketSeat(name: 'Ravi'),
          ],
        ),
        tripId: tripId,
        addBill: true,
        myShare: 10000,
      );

      final txns = await db.select(db.financeTransactionTable).get();
      expect(txns, hasLength(1));
      expect(txns.single.amount, 10000);
      expect(txns.single.notes, contains('Your share of ₹20000'));
    },
  );

  test(
    'shared trip bill writes only my share to Money automatically',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final travel = TravelService(db);

      final tripId = await travel.createTrip(
        name: 'Jaipur',
        start: DateTime(2026, 12, 30),
        end: DateTime(2027, 1, 1),
        people: const ['Neha'],
      );
      await travel.addBill(
        tripId: tripId,
        title: 'Hotel',
        amount: 20000,
        splitMode: SplitMode.equal,
      );

      final txns = await db.select(db.financeTransactionTable).get();
      expect(txns, hasLength(1));
      expect(txns.single.amount, 10000);
      expect(txns.single.notes, contains('Your share of ₹20000'));
    },
  );

  test('myShare = 0 does not charge personal Money', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final travel = TravelService(db);
    final bookings = BookingService(db);

    final tripId = await travel.createTrip(
      name: 'Mumbai',
      start: DateTime(2026, 12, 30),
      end: DateTime(2027, 1, 1),
    );
    await bookings.save(
      TicketDraft(
        kind: BookingKind.train,
        title: 'Rajdhani',
        from: 'Delhi',
        to: 'Mumbai',
        start: DateTime(2026, 12, 30, 16, 0),
        startTimed: true,
        price: 4000,
      ),
      tripId: tripId,
      addBill: true,
      myShare: 0,
    );

    final txns = await db.select(db.financeTransactionTable).get();
    expect(txns, isEmpty);
  });
}
