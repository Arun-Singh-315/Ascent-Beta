import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/travel_vault_bridge.dart';
import 'package:ascent/core/travel/trip_itinerary.dart';
import 'package:ascent/core/travel/trip_resume.dart';
import 'package:ascent/features/vault/models/vault_item_model.dart';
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
  group('TripItinerary structured multi-city model', () {
    final it = const TripItinerary(
      tripId: 'trip_1',
      startCity: 'Bhopal',
      stops: ['Delhi', 'Rishikesh', 'Delhi'],
      roundTrip: true,
    );

    test('round trip builds 4 legs and 3 independent stay slots', () {
      expect(it.hasRoute, isTrue);
      expect(it.isMultiCity, isTrue);
      expect(it.routeLine, 'Bhopal → Delhi → Rishikesh → Delhi → Bhopal');
      expect(it.expectedLegs.map((l) => l.label).toList(), [
        'Bhopal → Delhi',
        'Delhi → Rishikesh',
        'Rishikesh → Delhi',
        'Delhi → Bhopal',
      ]);
      expect(it.staySlots.map((s) => (s.city, s.isReturnStop)).toList(), [
        ('Delhi', false),
        ('Rishikesh', false),
        ('Delhi', true),
      ]);
    });

    test('one-way multi-city omits return leg to startCity', () {
      final oneWay = it.copyWith(roundTrip: false);
      expect(oneWay.routeLine, 'Bhopal → Delhi → Rishikesh → Delhi');
      expect(oneWay.expectedLegs.length, 3);
      expect(oneWay.staySlots.length, 3);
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

    test('International VisaState, docs, skip, readiness & JSON round-trip', () {
      final intl = TripItinerary(
        tripId: 'trip_1',
        scope: TripScope.international,
        startCity: 'Bhopal',
        stops: const ['Delhi', 'Tokyo', 'Osaka'],
        roundTrip: true,
        visaState: VisaState.haveIt,
        skippedLegs: {'leg:0:bhopal->delhi'},
        skippedDocs: const {'vaccination', 'idp'},
        customDocs: const ['Japan Rail Pass'],
      );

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
      // 1 skipped leg / 4, 0 hotels / 3, 4 docs ready (passport PDF + visa haveIt + 2 skipped) / 7
      expect(stats.legsDone, 1);
      expect(stats.legsTotal, 4);
      expect(stats.staysDone, 0);
      expect(stats.staysTotal, 3);
      expect(stats.docsDone, 4);
      expect(stats.docsTotal, 7);
      expect(
        intl.readinessLine([passportDoc]),
        'Tickets 1/4 · Hotels 0/3 · Docs 4/7',
      );

      final decoded = TripItinerary.fromJson('trip_1', intl.toJson());
      expect(decoded.scope, TripScope.international);
      expect(decoded.startCity, 'Bhopal');
      expect(decoded.stops, ['Delhi', 'Tokyo', 'Osaka']);
      expect(decoded.roundTrip, isTrue);
      expect(decoded.visaState, VisaState.haveIt);
    });

    test('migrates legacy flat route JSON cleanly without data loss', () {
      final legacy = TripItinerary.fromJson('trip_1', {
        'scope': 'domestic',
        'route': ['Bhopal', 'Delhi', 'Rishikesh', 'Delhi', 'Bhopal'],
      });
      expect(legacy.startCity, 'Bhopal');
      expect(legacy.stops, ['Delhi', 'Rishikesh', 'Delhi']);
      expect(legacy.roundTrip, isTrue);
    });

    test('matches Indian station codes & international airport codes safely', () {
      expect(placeMatchesCity('BPL', 'Bhopal'), isTrue);
      expect(placeMatchesCity('RKMP', 'Bhopal'), isTrue);
      expect(placeMatchesCity('NDLS', 'Delhi'), isTrue);
      expect(placeMatchesCity('DEL - IGI Airport', 'Delhi'), isTrue);
      expect(placeMatchesCity('YNRK', 'Rishikesh'), isTrue);
      expect(placeMatchesCity('DXB', 'Dubai'), isTrue);
      expect(placeMatchesCity('HND', 'Tokyo'), isTrue);
      expect(placeMatchesCity('NRT', 'Tokyo'), isTrue);
      expect(placeMatchesCity('LHR', 'London'), isTrue);
      expect(placeMatchesCity('CDG', 'Paris'), isTrue);
      // Must NOT false-match substring "del" inside "model".
      expect(placeMatchesCity('Model Town', 'Delhi'), isFalse);

      final codeLeg = _booking(
        id: 'c1',
        kind: 'train',
        title: 'Vande Bharat',
        fromPlace: 'RKMP',
        toPlace: 'NDLS',
        startAt: DateTime(2026, 12, 10, 6),
      );
      final codeLeg2 = _booking(
        id: 'c2',
        kind: 'train',
        title: 'Yog Nagari Exp',
        fromPlace: 'NZM',
        toPlace: 'YNRK',
        startAt: DateTime(2026, 12, 11, 5),
      );
      final matched = matchLegs(it.expectedLegs, [codeLeg2, codeLeg]);
      expect(matched[it.expectedLegs[0].key]?.id, 'c1');
      expect(matched[it.expectedLegs[1].key]?.id, 'c2');
    });

    test('manual legLinks & stayLinks override voucher name mismatches', () {
      final mysteryHotel = _booking(
        id: 'mx',
        kind: 'stay',
        title: 'Grand Heritage Villa',
        toPlace: null,
        startAt: DateTime(2026, 12, 12, 14),
      );
      expect(matchStays(it.staySlots, [mysteryHotel]), isEmpty);
      final linked = matchStays(
        it.staySlots,
        [mysteryHotel],
        links: {it.staySlots[1].key: 'mx'},
      );
      expect(linked[it.staySlots[1].key]?.id, 'mx');
    });

    test('passport expiry 6-month rule & offline country quick info', () {
      final ret = DateTime(2026, 12, 20);
      expect(
        const TripItinerary(tripId: 't').passportValidity(ret),
        PassportValidity.unknown,
      );
      expect(
        TripItinerary(
          tripId: 't',
          passportExpiry: DateTime(2026, 12, 10),
        ).passportValidity(ret),
        PassportValidity.expired,
      );
      expect(
        TripItinerary(
          tripId: 't',
          passportExpiry: DateTime(2027, 4, 1),
        ).passportValidity(ret),
        PassportValidity.underSixMonths,
      );
      expect(
        TripItinerary(
          tripId: 't',
          passportExpiry: DateTime(2028, 1, 1),
        ).passportValidity(ret),
        PassportValidity.valid,
      );

      final tokyo = TripItinerary(
        tripId: 't',
        scope: TripScope.international,
        startCity: 'Delhi',
        stops: const ['Tokyo', 'Osaka'],
        passportExpiry: DateTime(2028, 5, 14),
        legLinks: const {'leg:0:delhi->tokyo': 'b9'},
        stayLinks: const {'stay:0:tokyo': 'h9'},
      );
      expect(tokyo.countryInfo('Japan')?.emergencyNumber, '110');
      expect(tokyo.resolvedEmergencyNumber('Japan'), '110');
      expect(detectCountryInfo(['Dubai'])?.currency, contains('AED'));
      expect(detectCountryInfo(['London'])?.emergencyNumber, '999');
      expect(detectCountryInfo(['New York'])?.emergencyNumber, '911');
      expect(detectCountryInfo(['Paris'])?.emergencyNumber, '112');

      final rt = TripItinerary.fromJson('t', tokyo.toJson());
      expect(rt.passportExpiry, DateTime(2028, 5, 14));
      expect(rt.legLinks, {'leg:0:delhi->tokyo': 'b9'});
      expect(rt.stayLinks, {'stay:0:tokyo': 'h9'});
    });

    test('Vault matcher, Passport expiry extractor & vaultDocLinks readiness', () {
      final now = DateTime(2026, 12, 25);
      final vaultItems = [
        VaultItem(
          id: 1,
          title: 'Indian Passport',
          category: VaultCategory.idDoc,
          fields: const {'expiryDate': '14/05/2029'},
          createdAt: now,
          updatedAt: now,
        ),
        VaultItem(
          id: 2,
          title: 'Aadhaar Card',
          category: VaultCategory.idDoc,
          fields: const {},
          createdAt: now,
          updatedAt: now,
        ),
        VaultItem(
          id: 3,
          title: 'Travel Insurance Policy',
          category: VaultCategory.document,
          fields: const {},
          createdAt: now,
          updatedAt: now,
        ),
        VaultItem(
          id: 4,
          title: 'Gmail Login',
          category: VaultCategory.login,
          fields: const {},
          createdAt: now,
          updatedAt: now,
        ),
      ];

      expect(
        matchingVaultItems(internationalDocTemplates[0], vaultItems)
            .map((i) => i.id)
            .toList(),
        [1],
      );
      expect(
        matchingVaultItems(domesticDocTemplates[0], vaultItems)
            .map((i) => i.id)
            .toList(),
        [2],
      );
      expect(
        matchingVaultItems(internationalDocTemplates[2], vaultItems)
            .map((i) => i.id)
            .toList(),
        [3],
      );
      expect(
        extractPassportExpiryFromVault(vaultItems.first),
        DateTime(2029, 5, 14),
      );

      final linked = const TripItinerary(
        tripId: 't',
        scope: TripScope.international,
        vaultDocLinks: {'passport': 1, 'intl_insurance': 3},
      );
      final stats = linked.readiness(const []);
      expect(stats.docsDone, 2);
      expect(
        TripItinerary.fromJson('t', linked.toJson()).vaultDocLinks,
        {'passport': 1, 'intl_insurance': 3},
      );
    });

    test('resolveTripResume keeps Return badge for single-city round trips and advances 0->1', () {
      final t = TripView(
        trip: TripRow(
          id: 't_delhi',
          name: 'Delhi',
          startDay: DateTime(2026, 12, 17),
          endDay: DateTime(2027, 1, 19),
          createdAt: DateTime(2026, 12, 1),
          updatedAt: DateTime(2026, 12, 1),
        ),
        people: const [],
        visits: const [],
        expenses: const [],
        shares: const [],
      );
      final emptyIt = const TripItinerary(tripId: 't_delhi');
      final before = resolveTripResume(
        trip: t,
        bookings: const [],
        itinerary: emptyIt,
      );
      expect(before.badges.map((b) => b.label).toList(), [
        'Outbound',
        'Return',
        'Hotel',
      ]);
      expect(before.doneCount, 0);
      expect(before.step, TripResumeStep.outbound);

      final outBooking = _booking(
        id: 'b_out',
        kind: 'train',
        title: 'Shatabdi Express',
        fromPlace: 'Bhopal',
        toPlace: 'Delhi',
        startAt: DateTime(2026, 12, 17, 15, 0),
        files: const [(id: 'f1', name: 'ticket.pdf')],
      );
      final after = resolveTripResume(
        trip: t,
        bookings: [outBooking],
        itinerary: emptyIt,
      );
      expect(after.outboundDone, isTrue);
      expect(after.returnDone, isFalse);
      expect(after.doneCount, 1);
      expect(after.step, TripResumeStep.returnLeg);
      expect(after.nextTitle, 'Return ticket');
    });
  });
}
