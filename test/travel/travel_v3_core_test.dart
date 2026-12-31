import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/metro_ticket_parser.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/trip_itinerary.dart';
import 'package:ascent/core/travel/trip_transit_watcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TripPurpose & structured Domestic/Intl documents', () {
    test('wedding domestic trip includes invite & avoids road-trip RC', () {
      final docs = structuredDocsForTrip(
        scope: TripScope.domestic,
        purpose: TripPurpose.wedding,
      );
      final keys = docs.map((d) => d.key).toSet();
      expect(keys, contains('wedding_invite'));
      expect(keys, contains('id_proof'));
      expect(keys, isNot(contains('passport')));
      expect(keys, isNot(contains('vehicle_rc')));
    });

    test('international medical trip separates passport, visa & reports', () {
      final docs = structuredDocsForTrip(
        scope: TripScope.international,
        purpose: TripPurpose.medical,
      );
      final keys = docs.map((d) => d.key).toSet();
      expect(keys, contains('passport'));
      expect(keys, contains('visa'));
      expect(keys, contains('forex_esim'));
      expect(keys, contains('medical_reports'));
      expect(
        TripDocSection.forTrip(
          scope: TripScope.international,
          purpose: TripPurpose.medical,
        ),
        containsAll([
          TripDocSection.passport,
          TripDocSection.visa,
          TripDocSection.healthIntl,
          TripDocSection.forex,
        ]),
      );
    });

    test('road trip adds RC & PUC under vehicle section', () {
      final docs = structuredDocsForTrip(
        scope: TripScope.domestic,
        purpose: TripPurpose.roadTrip,
      );
      final keys = docs.map((d) => d.key).toSet();
      expect(keys, containsAll(['vehicle_rc', 'vehicle_puc']));
    });

    test('maskSensitiveValue hides leading characters cleanly', () {
      expect(maskSensitiveValue('P1234567'), '•••• 4567');
      expect(maskSensitiveValue('123'), '•••');
      expect(maskSensitiveValue(''), '');
    });
  });

  group('TripTimingStage engine (right thing at right time)', () {
    final now = DateTime(2026, 12, 28, 10, 0);

    test('hides packing >48h ahead and reveals only inside 48h', () {
      final early = resolveTripStage(
        startDay: now.add(const Duration(days: 20)),
        endDay: now.add(const Duration(days: 24)),
        startedAt: null,
        endedAt: null,
        now: now,
      );
      expect(early, TripTimingStage.earlyPlanning);
      expect(early.showsPackingProminent, isFalse);
      expect(early.shouldPromptStart, isFalse);

      final closer = resolveTripStage(
        startDay: now.add(const Duration(days: 5)),
        endDay: now.add(const Duration(days: 8)),
        startedAt: null,
        endedAt: null,
        now: now,
      );
      expect(closer, TripTimingStage.gettingCloser);
      expect(closer.showsPackingProminent, isFalse);

      final almost = resolveTripStage(
        startDay: now.add(const Duration(days: 2)),
        endDay: now.add(const Duration(days: 5)),
        startedAt: null,
        endedAt: null,
        now: now,
      );
      expect(almost, TripTimingStage.almostTime);
      expect(almost.showsPackingProminent, isTrue);
    });

    test('prompts Start trip on start date & goes live only after start', () {
      final onDay = resolveTripStage(
        startDay: DateTime(2026, 12, 28),
        endDay: DateTime(2026, 12, 31),
        startedAt: null,
        endedAt: null,
        now: now,
      );
      expect(onDay, TripTimingStage.readyToStart);
      expect(onDay.shouldPromptStart, isTrue);

      final live = resolveTripStage(
        startDay: DateTime(2026, 12, 28),
        endDay: DateTime(2026, 12, 31),
        startedAt: now,
        endedAt: null,
        now: now,
      );
      expect(live, TripTimingStage.live);
      expect(live.shouldPromptStart, isFalse);
    });

    test('nextPrepSuggestion advances 1-at-a-time & skips dismissed', () {
      final s1 = nextPrepSuggestion(
        purpose: TripPurpose.wedding,
        scope: TripScope.domestic,
        stage: TripTimingStage.earlyPlanning,
        existing: const [],
        dismissed: const {},
      );
      expect(s1, isNotNull);
      expect(s1!.key, 'wed_rsvp');

      final s2 = nextPrepSuggestion(
        purpose: TripPurpose.wedding,
        scope: TripScope.domestic,
        stage: TripTimingStage.earlyPlanning,
        existing: const [],
        dismissed: {s1.key},
      );
      expect(s2, isNotNull);
      expect(s2!.key, isNot(s1.key));
      expect(s2.key, 'wed_gift');

      final almost = nextPrepSuggestion(
        purpose: TripPurpose.wedding,
        scope: TripScope.domestic,
        stage: TripTimingStage.almostTime,
        existing: const [],
        dismissed: const {},
        hasRain: true,
      );
      expect(almost?.key, 'weather_rain');
    });
  });

  group('TripItinerary v3 serialization & backward compatibility', () {
    test('loads legacy v2 JSON seamlessly with safe defaults', () {
      final legacy = TripItinerary.fromJson('t1', {
        'scope': 'domestic',
        'startCity': 'Bhopal',
        'stops': ['Goa'],
        'roundTrip': true,
      });
      expect(legacy.purpose, TripPurpose.vacation);
      expect(legacy.startedAt, isNull);
      expect(legacy.prepItems, isEmpty);
      expect(legacy.events, isEmpty);
      expect(legacy.transitPrompts, isEmpty);
    });

    test('round-trips all v3 fields cleanly', () {
      final orig = TripItinerary(
        tripId: 't2',
        scope: TripScope.international,
        purpose: TripPurpose.wedding,
        startCity: 'Delhi',
        stops: const ['Jaipur'],
        startedAt: DateTime(2026, 12, 28, 9, 30),
        watchEnabled: true,
        lockedDocSections: const {'passport', 'visa'},
        lockedDocKeys: const {'wedding_invite'},
        docMeta: {
          'passport': TripDocMeta(
            refNumber: 'P9876543',
            expiry: DateTime(2030, 5, 1),
            sensitive: true,
          ),
        },
        prepItems: const [
          TripPrepItem(
            id: 'p1',
            title: 'Jacket',
            category: TripPrepCategory.carry,
            timing: TripPrepTiming.twoDays,
          ),
        ],
        dismissedSuggestions: const {'wed_rsvp'},
        events: [
          TripEventItem(
            id: 'e1',
            title: 'Sangeet',
            at: DateTime(2026, 12, 28, 19, 0),
            timed: true,
            venue: 'City Palace',
          ),
        ],
        transitPrompts: [
          TripTransitPrompt(
            id: 'tr1',
            kind: TripTransitKind.metro,
            title: 'Used the metro?',
            subtitle: 'Scan ticket',
            at: DateTime(2026, 12, 28, 11, 0),
          ),
        ],
      );
      final restored = TripItinerary.fromJson('t2', orig.toJson());
      expect(restored.purpose, TripPurpose.wedding);
      expect(restored.watchEnabled, isTrue);
      expect(restored.lockedDocSections, containsAll(['passport', 'visa']));
      expect(restored.docMeta['passport']?.refNumber, 'P9876543');
      expect(restored.prepItems.single.title, 'Jacket');
      expect(restored.events.single.title, 'Sangeet');
      expect(restored.pendingTransitPrompts.single.kind, TripTransitKind.metro);
      expect(
        restored.isDocLocked(
          const StructuredDocSlot(
            key: 'passport',
            title: 'Passport',
            subtitle: '',
            section: TripDocSection.passport,
          ),
        ),
        isTrue,
      );
    });
  });

  group('Indian Metro ticket extraction & BookingKind.metro', () {
    test('extracts DMRC Yellow Line QR ticket', () {
      const sample = '''
Delhi Metro Rail Corporation (DMRC)
QR Ticket · Yellow Line
From: Rajiv Chowk
To: Hauz Khas
Passengers: 2
Total Fare: ₹80.00
Ticket ID: DMRC9948271
28 Dec 2026 11:45 AM
''';
      expect(looksLikeMetroTicket(sample), isTrue);
      final m = parseMetroTicket(sample, now: DateTime(2026, 12, 28));
      expect(m.operatorName, 'Delhi Metro (DMRC)');
      expect(m.city, 'Delhi');
      expect(m.fromStation, 'Rajiv Chowk');
      expect(m.toStation, 'Hauz Khas');
      expect(m.fare, 80.0);
      expect(m.passengers, 2);
      expect(m.ticketRef, 'DMRC9948271');
      expect(m.lineName, 'Yellow Line');
      expect(m.timed, isTrue);

      final draft = const TicketParser().parse(
        sample,
        now: DateTime(2026, 12, 28),
      );
      expect(draft.kind, BookingKind.metro);
      expect(draft.from, 'Rajiv Chowk');
      expect(draft.to, 'Hauz Khas');
      expect(draft.price, 80.0);
    });

    test('extracts Namma Metro (BMRCL) arrow ticket from Paytm/WhatsApp', () {
      const sample =
          'BMRCL Namma Metro Purple Line Indiranagar → Majestic Fare Rs. 30 Ticket No: BMR123456 28/12/2026 14:20';
      final m = parseMetroTicket(sample, now: DateTime(2026, 12, 28));
      expect(m.operatorName, 'Namma Metro (BMRCL)');
      expect(m.city, 'Bengaluru');
      expect(m.fromStation, contains('Indiranagar'));
      expect(m.toStation, 'Majestic');
      expect(m.fare, 30.0);
      expect(m.ticketRef, 'BMR123456');
    });

    test('extracts Mumbai Metro smart card recharge', () {
      const sample =
          'Mumbai Metro Smart Card Recharge INR 500 Order ID: MM987654 28 Dec 2026';
      final m = parseMetroTicket(sample, now: DateTime(2026, 12, 28));
      expect(m.operatorName, 'Mumbai Metro');
      expect(m.ticketType, 'Smart Card Recharge');
      expect(m.fare, 500.0);
    });
  });

  group('TripTransitWatcher (SMS & hop prompts)', () {
    test('detects Uber/Ola cab SMS & rejects OTPs or cancellations', () {
      final cab = detectTransitHintFromSms(
        'Your Uber ride fare is Rs 342.50. Thank you for riding.',
      );
      expect(cab, isNotNull);
      expect(cab!.kind, TripTransitKind.cab);
      expect(cab.amount, 342.50);

      final metro = detectTransitHintFromSms(
        'DMRC QR ticket from Noida Sector 18 to Botanical Garden Rs 20',
      );
      expect(metro, isNotNull);
      expect(metro!.kind, TripTransitKind.metro);
      expect(metro.fromPlace, 'Noida Sector 18');
      expect(metro.toPlace, 'Botanical Garden');

      final fastag = detectTransitHintFromSms(
        'FASTag Rs 115 deducted at Kherki Daula toll plaza.',
      );
      expect(fastag?.kind, TripTransitKind.toll);

      expect(
        detectTransitHintFromSms('Your OTP for Uber login is 482910'),
        isNull,
      );
      expect(
        detectTransitHintFromSms('Your Ola cab ride has been cancelled.'),
        isNull,
      );
    });

    test('detects local transit hop >= 1.5 km and ignores tiny walks', () {
      final t0 = DateTime(2026, 12, 28, 12, 0);
      TripPointRow pt(String id, double lat, double lon, int min) {
        final at = t0.add(Duration(minutes: min));
        return TripPointRow(
          id: id,
          tripId: 't1',
          lat: lat,
          lon: lon,
          at: at,
          createdAt: at,
          updatedAt: at,
        );
      }

      // ~4 km hop in 20 min
      final hop = detectTransitHop(
        [pt('1', 28.6139, 77.2090, 0), pt('2', 28.6499, 77.2090, 20)],
        seenIds: const {},
        now: t0.add(const Duration(minutes: 25)),
      );
      expect(hop, isNotNull);
      expect(hop!.source, 'movement');

      // Deduped on same hour bucket
      final dup = detectTransitHop(
        [pt('1', 28.6139, 77.2090, 0), pt('2', 28.6499, 77.2090, 20)],
        seenIds: {hop.id},
        now: t0.add(const Duration(minutes: 25)),
      );
      expect(dup, isNull);

      // Tiny ~150m walk ignored
      final walk = detectTransitHop(
        [pt('1', 28.6139, 77.2090, 0), pt('2', 28.6150, 77.2090, 20)],
        seenIds: const {},
        now: t0.add(const Duration(minutes: 25)),
      );
      expect(walk, isNull);
    });
  });
}
