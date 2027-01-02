import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/travel_slot_truth.dart';
import 'package:ascent/core/travel/trip_itinerary.dart';
import 'package:flutter_test/flutter_test.dart';

BookingView _booking({
  required String id,
  required BookingKind kind,
  required DateTime startAt,
  DateTime? endAt,
  String? ref,
  double? price,
  String? address,
  String status = 'confirmed',
  bool hasFile = false,
}) => BookingView(
  BookingRow(
    id: id,
    tripId: 't1',
    kind: kind.name,
    title: '$kind $id',
    startAt: startAt,
    startTimed: true,
    endAt: endAt,
    endTimed: endAt != null,
    ref: ref,
    price: price,
    address: address,
    status: status,
    createdAt: startAt,
    updatedAt: startAt,
  ),
  const [],
  files: hasFile ? const [(id: 'f1', name: 'ticket.pdf')] : const [],
);

void main() {
  group('bookingNeedsPdf', () {
    final now = DateTime(2027, 1, 10, 9, 0);

    test('flags active transit tickets without files', () {
      expect(
        bookingNeedsPdf(
          _booking(id: '1', kind: BookingKind.train, startAt: now),
        ),
        isTrue,
      );
      expect(
        bookingNeedsPdf(
          _booking(id: '2', kind: BookingKind.flight, startAt: now),
        ),
        isTrue,
      );
      expect(
        bookingNeedsPdf(_booking(id: '3', kind: BookingKind.bus, startAt: now)),
        isTrue,
      );
      expect(
        bookingNeedsPdf(
          _booking(
            id: '4',
            kind: BookingKind.train,
            startAt: now,
            hasFile: true,
          ),
        ),
        isFalse,
      );
      expect(
        bookingNeedsPdf(
          _booking(
            id: '5',
            kind: BookingKind.flight,
            startAt: now,
            status: 'cancelled',
          ),
        ),
        isFalse,
      );
    });

    test('flags stays ONLY when both ref AND price > 0 are present', () {
      // Name only
      expect(
        bookingNeedsPdf(
          _booking(id: 's1', kind: BookingKind.stay, startAt: now),
        ),
        isFalse,
      );
      // Address only (old bug!)
      expect(
        bookingNeedsPdf(
          _booking(
            id: 's2',
            kind: BookingKind.stay,
            startAt: now,
            address: '12 Lake Road',
          ),
        ),
        isFalse,
      );
      // Price only without ref
      expect(
        bookingNeedsPdf(
          _booking(id: 's3', kind: BookingKind.stay, startAt: now, price: 3500),
        ),
        isFalse,
      );
      // Ref only without price
      expect(
        bookingNeedsPdf(
          _booking(
            id: 's4',
            kind: BookingKind.stay,
            startAt: now,
            ref: 'HTL99',
          ),
        ),
        isFalse,
      );
      // Paid stay with booking ref -> genuinely needs voucher PDF
      expect(
        bookingNeedsPdf(
          _booking(
            id: 's5',
            kind: BookingKind.stay,
            startAt: now,
            ref: 'HTL99',
            price: 3500,
          ),
        ),
        isTrue,
      );
      // Paid stay with PDF saved -> OK
      expect(
        bookingNeedsPdf(
          _booking(
            id: 's6',
            kind: BookingKind.stay,
            startAt: now,
            ref: 'HTL99',
            price: 3500,
            hasFile: true,
          ),
        ),
        isFalse,
      );
    });
  });

  group('isStaySorted & isQuickOuting', () {
    final now = DateTime(2027, 1, 10, 9, 0);

    test(
      'honors own stay, skipped stay step, 1-day trip, and chapter needsStay',
      () {
        expect(
          isStaySorted(
            it: const TripItinerary(tripId: 't1'),
            stays: const [],
            isOneDay: false,
          ),
          isFalse,
        );
        expect(
          isStaySorted(
            it: const TripItinerary(tripId: 't1', skippedStays: {'own'}),
            stays: const [],
            isOneDay: false,
          ),
          isTrue,
        );
        expect(
          isStaySorted(
            it: const TripItinerary(tripId: 't1', skippedSteps: {'stay'}),
            stays: const [],
            isOneDay: false,
          ),
          isTrue,
        );
        expect(
          isStaySorted(
            it: const TripItinerary(tripId: 't1'),
            stays: const [],
            isOneDay: true,
          ),
          isTrue,
        );
        expect(
          isStaySorted(
            it: const TripItinerary(
              tripId: 't1',
              cityChapters: [
                TripCityChapter(id: 'c1', city: 'Jaipur', needsStay: false),
              ],
            ),
            stays: const [],
            isOneDay: false,
          ),
          isTrue,
        );
        expect(
          isStaySorted(
            it: const TripItinerary(tripId: 't1'),
            stays: [_booking(id: 's1', kind: BookingKind.stay, startAt: now)],
            isOneDay: false,
          ),
          isTrue,
        );
      },
    );

    test('detects quick outings consistently', () {
      const outing = TripItinerary(
        tripId: 'o1',
        skippedSteps: {'arrive', 'stay', 'depart', 'docs'},
      );
      expect(outing.isQuickOuting, isTrue);
      expect(isQuickOutingItinerary(outing), isTrue);
      expect(const TripItinerary(tripId: 't1').isQuickOuting, isFalse);
    });
  });

  group('nextUpcomingLeg', () {
    final now = DateTime(2027, 1, 10, 12, 0);

    test('skips departed legs and picks earliest upcoming active leg', () {
      final departed = _booking(
        id: 'past',
        kind: BookingKind.train,
        startAt: DateTime(2027, 1, 9, 8, 0),
        endAt: DateTime(2027, 1, 9, 16, 0),
      );
      final cancelled = _booking(
        id: 'cancel',
        kind: BookingKind.flight,
        startAt: DateTime(2027, 1, 10, 13, 0),
        status: 'cancelled',
      );
      final next = _booking(
        id: 'next',
        kind: BookingKind.flight,
        startAt: DateTime(2027, 1, 11, 10, 0),
      );
      final later = _booking(
        id: 'later',
        kind: BookingKind.train,
        startAt: DateTime(2027, 1, 15, 18, 0),
      );

      expect(
        nextUpcomingLeg([later, departed, cancelled, next], now)?.id,
        'next',
      );
    });

    test('falls back to most recent leg when all legs are in the past', () {
      final earlier = _booking(
        id: 'e',
        kind: BookingKind.train,
        startAt: DateTime(2027, 1, 2, 8, 0),
      );
      final recent = _booking(
        id: 'r',
        kind: BookingKind.flight,
        startAt: DateTime(2027, 1, 8, 18, 0),
      );
      expect(nextUpcomingLeg([recent, earlier], now)?.id, 'r');
    });
  });
}
