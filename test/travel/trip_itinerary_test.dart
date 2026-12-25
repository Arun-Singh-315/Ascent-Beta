import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/trip_itinerary.dart';
import 'package:flutter_test/flutter_test.dart';

BookingView _booking({
  required String id,
  required String kind,
  required String title,
  required DateTime startAt,
  String? fromPlace,
  String? toPlace,
  String? address,
  String? note,
  String status = 'confirmed',
  List<({String id, String name})> files = const [],
}) => BookingView(
  BookingRow(
    id: id,
    tripId: 'trip_1',
    kind: kind,
    title: title,
    status: status,
    startAt: startAt,
    startTimed: true,
    endTimed: true,
    fromPlace: fromPlace,
    toPlace: toPlace,
    address: address,
    note: note,
    createdAt: startAt,
    updatedAt: startAt,
  ),
  const [],
  files: files,
);

void main() {
  group('parseRouteInput', () {
    test('parses arrow, ascii arrow, comma, and spaced hyphen chains', () {
      expect(
        parseRouteInput('Bhopal → Delhi → Rishikesh → Delhi → Bhopal'),
        ['Bhopal', 'Delhi', 'Rishikesh', 'Delhi', 'Bhopal'],
      );
      expect(parseRouteInput('Bhopal -> Delhi --> Rishikesh'), [
        'Bhopal',
        'Delhi',
        'Rishikesh',
      ]);
      expect(parseRouteInput('Bhopal, Delhi, Rishikesh'), [
        'Bhopal',
        'Delhi',
        'Rishikesh',
      ]);
      expect(parseRouteInput('Bhopal - Delhi - Rishikesh'), [
        'Bhopal',
        'Delhi',
        'Rishikesh',
      ]);
    });

    test('preserves hyphenated city names and collapses adjacent dupes', () {
      expect(parseRouteInput('Chennai → Porto-Novo → Porto-Novo → Goa'), [
        'Chennai',
        'Porto-Novo',
        'Goa',
      ]);
    });
  });

  group('TripItinerary multi-city model', () {
    final route = ['Bhopal', 'Delhi', 'Rishikesh', 'Delhi', 'Bhopal'];
    final it = TripItinerary(tripId: 'trip_1', routeCities: route);

    test('generates 4 legs and 3 independent stay slots (revisited Delhi)', () {
      expect(it.isMultiCity, isTrue);
      expect(it.expectedLegs.map((l) => l.label).toList(), [
        'Bhopal → Delhi',
        'Delhi → Rishikesh',
        'Rishikesh → Delhi',
        'Delhi → Bhopal',
      ]);
      expect(
        it.staySlots.map((s) => (s.city, s.isReturnStop)).toList(),
        [
          ('Delhi', false),
          ('Rishikesh', false),
          ('Delhi', true),
        ],
      );
    });

    test('matchLegs and matchStays bind chronologically without reuse', () {
      final b1 = _booking(
        id: 'l1',
        kind: 'train',
        title: 'Shatabdi',
        fromPlace: 'Bhopal Jn',
        toPlace: 'New Delhi',
        startAt: DateTime(2026, 12, 10, 15),
      );
      final b2 = _booking(
        id: 'l2',
        kind: 'bus',
        title: 'Volvo',
        fromPlace: 'Delhi',
        toPlace: 'Rishikesh',
        startAt: DateTime(2026, 12, 11, 22),
      );
      final b3 = _booking(
        id: 'l3',
        kind: 'train',
        title: 'Jan Shatabdi',
        fromPlace: 'Rishikesh',
        toPlace: 'Delhi',
        startAt: DateTime(2026, 12, 14, 15),
      );
      final h1 = _booking(
        id: 'h1',
        kind: 'stay',
        title: 'Hotel Connaught',
        toPlace: 'Delhi',
        startAt: DateTime(2026, 12, 10, 23),
      );
      final h2 = _booking(
        id: 'h2',
        kind: 'stay',
        title: 'Ganga Stay',
        toPlace: 'Rishikesh',
        startAt: DateTime(2026, 12, 12, 10),
      );
      final h3 = _booking(
        id: 'h3',
        kind: 'stay',
        title: 'Airport Hotel',
        toPlace: 'Delhi',
        startAt: DateTime(2026, 12, 14, 21),
      );

      final legs = matchLegs(it.expectedLegs, [b3, b1, b2]);
      expect(legs.length, 3);
      expect(legs[it.expectedLegs[0].key]?.id, 'l1');
      expect(legs[it.expectedLegs[1].key]?.id, 'l2');
      expect(legs[it.expectedLegs[2].key]?.id, 'l3');
      expect(legs[it.expectedLegs[3].key], isNull);

      final stays = matchStays(it.staySlots, [h3, h1, h2]);
      expect(stays.length, 3);
      expect(stays[it.staySlots[0].key]?.id, 'h1');
      expect(stays[it.staySlots[1].key]?.id, 'h2');
      expect(stays[it.staySlots[2].key]?.id, 'h3');
    });

    test('International docs, offline doc tags, skip & readiness counts', () {
      final intl = TripItinerary(
        tripId: 'trip_1',
        scope: TripScope.international,
        routeCities: route,
        skippedLegs: {it.expectedLegs[3].key},
        checkedDocs: {'visa'},
        skippedDocs: {'vaccination', 'idp'},
        customDocs: ['Japan Rail Pass'],
      );

      expect(intl.isInternational, isTrue);
      expect(intl.docs.any((d) => d.key == 'passport'), isTrue);
      expect(intl.docs.any((d) => d.key == 'visa'), isTrue);
      expect(intl.docs.any((d) => d.title == 'Japan Rail Pass'), isTrue);

      final passportDoc = _booking(
        id: 'doc_p',
        kind: 'other',
        title: 'Passport',
        note: docNoteTag('passport'),
        startAt: DateTime(2026, 12, 1),
        files: const [(id: 'f1', name: 'passport.pdf')],
      );
      expect(isDocBooking(passportDoc), isTrue);
      expect(matchDocBooking('passport', [passportDoc])?.id, 'doc_p');

      final stats = intl.readiness([passportDoc]);
      // 1 skipped leg out of 4, 0 stays out of 3, 4 docs ready out of 7.
      expect(stats.legsDone, 1);
      expect(stats.legsTotal, 4);
      expect(stats.staysDone, 0);
      expect(stats.staysTotal, 3);
      expect(stats.docsDone, 4);
      expect(stats.docsTotal, 7);
      expect(stats.allReady, isFalse);
      expect(intl.readinessLine([passportDoc]), 'Legs 1/4 · Stays 0/3 · Docs 4/7');

      final jsonRoundTrip = TripItinerary.fromJson('trip_1', intl.toJson());
      expect(jsonRoundTrip.scope, TripScope.international);
      expect(jsonRoundTrip.routeCities, route);
      expect(jsonRoundTrip.skippedLegs, intl.skippedLegs);
      expect(jsonRoundTrip.checkedDocs, intl.checkedDocs);
      expect(jsonRoundTrip.skippedDocs, intl.skippedDocs);
      expect(jsonRoundTrip.customDocs, intl.customDocs);
    });
  });
}
