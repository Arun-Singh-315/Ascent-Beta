import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ascent/core/database/app_database.dart';
import 'package:ascent/core/travel/booking_service.dart';
import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/ticket_reader.dart';
import 'package:ascent/core/travel/travel_service.dart';
import 'package:ascent/core/travel/trip_facts.dart';
import 'package:ascent/features/travel/booking/booking_answer.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late BookingService s;
  var now = DateTime(2026, 12, 16, 10);
  const parser = TicketParser();
  TicketDraft read(String t, [BookingKind? k]) =>
      parser.parse(t, now: now, hint: k, typed: true);

  setUp(() async {
    now = DateTime(2026, 12, 16, 10);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    s = BookingService(db, clock: () => now);
    await db
        .into(db.userProfileTable)
        .insert(UserProfileTableCompanion.insert(name: 'Arun Singh'));
  });
  tearDown(() => db.close());

  const ers = '''
Electronic Reservation Slip
PNR 2453180967 Train No 12824
From DELHI NZM (NZM) To PENDRA ROAD (PND)
Departure 17:25 19-Dec-2026 Arrival 09:35 20-Dec-2026
1 ARUN SINGH 28 M CNF/S4/33/LOWER
2 RAVI KUMAR 29 M CNF/S4/34/MIDDLE
3 NEHA SHARMA 27 F CNF/S4/35/UPPER
Total Fare 1,950.00''';
  TicketDraft train() => parser.parse(ers, now: now);
  TicketDraft hotel() => parser.parse('''
Hotel Shreemata Sadan
Booking ID: NH73
Address: Near Narmada Temple, Amarkantak, Madhya Pradesh 484886
Check-in: 20 Dec 2026, 12:00 PM
Check-out: 22 Dec 2026, 11:00 AM
Total Amount: 6,000''', now: now);

  test('of two trips on the same days, a ticket joins where it goes', () async {
    final hampi = await s.travel.createTrip(
      name: 'Hampi',
      start: DateTime(2026, 12, 19),
      end: DateTime(2026, 12, 22),
    );
    final at = DateTime(2026, 12, 16);
    await db
        .into(db.tripPlanTable)
        .insert(
          TripPlanTableCompanion.insert(
            id: hampi,
            place: 'Hampi',
            lat: 15.33,
            lon: 76.46,
            facts: Value(
              jsonEncode(
                const TripFacts(
                  station: HubStop(code: 'HPT', name: 'Hosapete', km: 11),
                ).toJson(),
              ),
            ),
            createdAt: at,
            updatedAt: at,
          ),
        );
    final other = await s.travel.createTrip(
      name: 'Anuppur',
      start: DateTime(2026, 12, 19),
      end: DateTime(2026, 12, 22),
    );
    final day = DateTime(2026, 12, 19, 15, 30);
    Future<String?> goes(TicketDraft d) async => (await s.tripFor(d))?.id;
    expect(
      await goes(
        TicketDraft(kind: BookingKind.train, start: day, to: 'Hosapete Jn'),
      ),
      hampi,
    );
    expect(
      await goes(
        TicketDraft(kind: BookingKind.train, start: day, from: 'Hosapete'),
      ),
      hampi,
      reason: 'and the way home',
    );
    expect(
      await goes(TicketDraft(kind: BookingKind.bus, start: day, to: 'Anuppur')),
      other,
    );
    expect(
      await goes(TicketDraft(kind: BookingKind.bus, start: day, to: 'Pune')),
      isNotNull,
      reason: 'a change on the way still belongs to these days',
    );
  });

  test(
    'a ticket starts its trip: name, days, people, seats, bill, reminder',
    () async {
      final r = await s.save(
        train(),
        files: [
          TicketFile('a.pdf', Uint8List.fromList([1, 2, 3])),
        ],
        addBill: true,
        remind: true,
      );
      expect(r.newTrip, isTrue);
      final t = (await s.travel.trip(r.tripId))!;
      expect(t.trip.name, 'Pendra Road');
      expect(t.trip.startDay, DateTime(2026, 12, 19));
      expect(t.trip.endDay, DateTime(2026, 12, 20));
      expect(t.people.map((p) => p.name), ['You', 'Ravi', 'Neha']);
      final b = (await s.booking(r.id))!;
      expect(b.seats.map((x) => t.nameOf(x.personId)), ['You', 'Ravi', 'Neha']);
      expect(b.seatLine, 'S4, 33 to 35');
      expect(b.files.single.name, 'a.pdf');
      expect((await s.file(b.files.single.id))!.bytes, [1, 2, 3]);
      expect(t.total, 1950);
      expect(t.myShare, 650);
      final rem = (await db.reminderDao.getReminderById(b.row.reminderId!))!;
      expect(rem.scheduledAt, DateTime(2026, 12, 19, 15, 25));
      expect(rem.title, 'Train to Pendra Road at 17:25');
      expect(rem.alertSyncPending, isTrue);
    },
  );

  test('the hotel joins the same trip without stretching explicit dates', () async {
    final a = await s.save(train());
    final b = await s.save(hotel());
    expect(b.tripId, a.tripId);
    expect(b.newTrip, isFalse);
    final t = (await s.travel.trip(a.tripId))!;
    // Explicit/initial dates stay untouched; tripFor matches via booking span.
    expect(t.trip.endDay, DateTime(2026, 12, 20));
    expect((await s.bookings(tripId: a.tripId)).length, 2);
  });

  test('a hotel alone names the trip after its town', () async {
    final r = await s.save(hotel());
    expect((await s.travel.trip(r.tripId))!.trip.name, 'Amarkantak');
  });

  test('the same PNR updates: one booking, one bill, new seats', () async {
    final wl = parser.parse(
      'PNR:2453180999,TRN:12823,DOJ:22-12-26,SL,PND-NZM,DP:16:24,GNWL 12,GNWL 13,Fare:2000',
      now: now,
    );
    final a = await s.save(wl, addBill: true, remind: true);
    expect((await s.booking(a.id))!.status, BookingStatus.waiting);
    final ok = parser.parse(
      'PNR:2453180999,TRN:12823,DOJ:22-12-26,SL,PND-NZM,DP:17:10,S2 11,S2 12,Fare:2000',
      now: now,
    );
    final b = await s.save(ok, addBill: true);
    expect(b.id, a.id);
    expect(b.updated, isTrue);
    final v = (await s.booking(a.id))!;
    expect(v.status, BookingStatus.confirmed);
    expect(v.seatLine, 'S2, 11, 12');
    expect((await s.bookings()).length, 1);
    expect((await s.travel.trip(a.tripId))!.total, 2000);
    // The train left later, so its reminder moved; only one exists.
    final rems = await db.select(db.reminderTable).get();
    expect(rems.single.scheduledAt, DateTime(2026, 12, 22, 15, 10));
  });

  test('a cancelled ticket loses its reminder and stops counting', () async {
    final a = await s.save(train(), remind: true);
    await s.save(train().copyWith(status: BookingStatus.cancelled));
    final v = (await s.booking(a.id))!;
    expect(v.cancelled, isTrue);
    expect(v.row.reminderId, isNull);
    expect(await db.select(db.reminderTable).get(), isEmpty);
    expect(await s.next(), isNull);
  });

  test(
    'delete takes bill, reminder and original; Undo brings all back',
    () async {
      final f = TicketFile('t.jpg', Uint8List.fromList([9]));
      final a = await s.save(train(), addBill: true, remind: true, files: [f]);
      final at = await s.delete(a.id);
      expect(await s.booking(a.id), isNull);
      expect(await s.byFile(f.hash), isNull);
      expect((await s.travel.trip(a.tripId))!.total, 0);
      expect(await db.select(db.reminderTable).get(), isEmpty);
      await s.restore(a.id, at);
      final v = (await s.booking(a.id))!;
      expect(v.files.length, 1);
      expect(v.row.reminderId, isNotNull);
      expect((await s.travel.trip(a.tripId))!.total, 1950);
    },
  );

  test('deleting the trip leaves no booking or reminder behind', () async {
    final a = await s.save(train(), remind: true);
    await s.travel.deleteTrip(a.tripId);
    expect(await s.bookings(), isEmpty);
    expect(await db.select(db.reminderTable).get(), isEmpty);
  });

  test('the same file is noticed', () async {
    final f = TicketFile('t.jpg', Uint8List.fromList([9, 9]));
    final a = await s.save(train(), files: [f]);
    expect((await s.byFile(f.hash))!.id, a.id);
    await s.save(train(), files: [f]);
    expect((await s.booking(a.id))!.files.length, 1);
  });

  group('gaps', () {
    test('taxi and the way home, then neither once booked', () async {
      final a = await s.save(train());
      await s.save(hotel());
      var v = await s.bookings(tripId: a.tripId);
      expect(tripGaps(v).map((g) => g.kind), [GapKind.ride, GapKind.wayHome]);
      expect(earlyArrival(v)!.reach, DateTime(2026, 12, 20, 9, 35));
      await s.save(read('taxi pendra road to amarkantak 20 dec 10 am'));
      await s.save(read('12823 pendra road to delhi nzm 22 dec 4:24 pm'));
      v = await s.bookings(tripId: a.tripId);
      expect(v.length, 4);
      expect(tripGaps(v), isEmpty);
    });
    test('a missing night is found; a night on the train is not', () async {
      await s.save(train());
      await s.save(read('12823 pendra road to delhi nzm 23 dec 4:24 pm'));
      final g = tripGaps(await s.bookings());
      expect(g.single.kind, GapKind.room);
      expect(g.single.title, '3 nights without a room');
    });
    test('a planned trip knows its nights before the way back', () async {
      await s.save(train());
      final v = await s.bookings();
      expect(tripGaps(v).map((g) => g.kind), [GapKind.wayHome]);
      final g = tripGaps(v, until: DateTime(2026, 12, 22));
      expect(g.first.title, '2 nights without a room');
    });
    test('nothing to say with one hotel', () async {
      await s.save(hotel());
      expect(tripGaps(await s.bookings()), isEmpty);
    });
  });

  test('questions about tickets are answered on the phone', () async {
    await s.save(train());
    await s.save(hotel());
    await s.save(read('6E 2134 del to goi 14 feb 7:30 am'));
    final b = await s.bookings();
    final t = await s.travel.trips();
    String? ask(String q) => bookingAnswer(q, b, t, now);
    expect(ask('when is my train'), contains('Sat 19 Dec, 17:25. In 3 days.'));
    expect(ask('what is my pnr?'), contains('PNR 2453180967'));
    expect(ask('when is my flight to goa'), contains('6E 2134'));
    expect(ask('which hotel is booked'), contains('Shreemata Sadan'));
    expect(tripAsked('show my trip to goa', t, now)?.trip.name, 'Goa');
    expect(
      tripAsked('how is my trip looking?', t, now)?.id,
      isNot((tripAsked('goa trip', t, now))?.id),
      reason: 'the nearest one when none is named',
    );
    expect(tripAsked('when is my train', t, now), isNull);
    expect(ask('when is my bus'), startsWith('No bus is saved'));
    expect(ask('what is left today?'), isNull);
  });

  test('the place asked for decides, not the word "train"', () async {
    final a = await s.save(train());
    await s.travel.editTrip(a.tripId, name: 'Amarkantak');
    final early = await s.travel.createTrip(
      name: 'Delhi',
      start: DateTime(2026, 12, 17),
      end: DateTime(2026, 12, 17),
    );
    await s.save(
      read(
        'train 12191 jabalpur to new delhi 17 dec 3:33 pm',
      ).copyWith(title: () => 'Train 12191'),
      tripId: early,
    );
    final b = await s.bookings();
    final t = await s.travel.trips();
    expect(
      bookingAnswer('when is my train to amarkantak', b, t, now),
      contains('12824'),
    );
    expect(bookingAnswer('when is my train', b, t, now), contains('12191'));
  });

  test('a trip months away is a different trip', () async {
    final a = await s.save(train());
    final b = await s.save(read('6E 2134 del to goi 14 feb 7:30 am'));
    expect(b.tripId, isNot(a.tripId));
    expect((await s.travel.trip(b.tripId))!.trip.name, 'Goa');
  });

  test('what cannot be saved says why', () async {
    expect(() => s.save(read('12824')), throwsArgumentError);
    expect(
      () => s.save(train().copyWith(end: () => DateTime(2026, 12, 18))),
      throwsArgumentError,
    );
    expect(await s.travel.trips(), isEmpty);
  });

  test('no reminder is made for a train that already left', () async {
    now = DateTime(2026, 12, 19, 17);
    final a = await s.save(train(), remind: true);
    expect((await s.booking(a.id))!.row.reminderId, isNull);
  });

  test('places near the room are kept, and join the trip once', () async {
    final a = await s.save(hotel());
    const p = NearbyPlace(
      name: 'Narmada temple',
      lat: 22.6,
      lon: 81.7,
      meters: 310,
    );
    await s.saveNearby(a.id, const LocationFix(22.6, 81.7), const [p]);
    final b = (await s.booking(a.id))!;
    expect(BookingService.nearbyOf(b.row)!.single.away, 'About 300 m');
    expect(
      await s.addStops(a.tripId, const [p], day: DateTime(2026, 12, 20)),
      1,
    );
    expect(await s.addStops(a.tripId, const [p]), 0);
    expect((await s.stops(a.tripId)).single.day, DateTime(2026, 12, 20));
  });

  test('a table read column by column goes back to rows', () {
    expect(
      ticketRows(const [
        ('1 ARUN SINGH', Rect.fromLTWH(0, 100, 80, 12)),
        ('2 RAVI KUMAR', Rect.fromLTWH(0, 120, 80, 12)),
        ('28 M', Rect.fromLTWH(100, 101, 30, 12)),
        ('29 M', Rect.fromLTWH(100, 121, 30, 12)),
        ('CNF/S4/33', Rect.fromLTWH(150, 99, 60, 12)),
        ('CNF/S4/34', Rect.fromLTWH(150, 119, 60, 12)),
      ]),
      '1 ARUN SINGH  28 M  CNF/S4/33\n2 RAVI KUMAR  29 M  CNF/S4/34',
    );
  });

  test(
    'updating from 41 adds bookings and keeps every trip and bill',
    () async {
      final dir = await Directory.systemTemp.createTemp('ascent_v41');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/db.sqlite');
      final old = AppDatabase.forTesting(NativeDatabase(file));
      final t = TravelService(old);
      final id = await t.createTrip(name: 'Goa', people: ['Ravi']);
      await t.addBill(tripId: id, title: 'Dinner', amount: 400);
      for (final n in [
        'trip_bookings',
        'trip_booking_seats',
        'trip_booking_files',
        'trip_stops',
      ]) {
        await old.customStatement('DROP TABLE $n');
      }
      await old.customStatement('PRAGMA user_version = 41');
      await old.close();
      final up = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(up.close);
      final s2 = BookingService(up, clock: () => now);
      expect((await s2.travel.trip(id))!.total, 400);
      expect(await s2.bookings(), isEmpty);
      await s2.save(train());
      expect((await s2.bookings()).length, 1);
    },
  );

  test('a trip named after a station takes the town you stay in', () async {
    final t = await s.save(train());
    await s.save(hotel(), tripId: t.tripId);
    expect((await s.travel.trip(t.tripId))!.trip.name, 'Amarkantak');
  });

  test('a trip name you chose is kept', () async {
    final id = await s.travel.createTrip(name: 'Narmada with friends');
    await s.save(train(), tripId: id);
    await s.save(hotel(), tripId: id);
    expect((await s.travel.trip(id))!.trip.name, 'Narmada with friends');
  });

  test(
    'a trip you planned keeps its town when a room nearby is added',
    () async {
      final id = await s.travel.createTrip(name: 'Anuppur');
      // The ticket comes a day after the plan.
      final later = BookingService(
        s.db,
        clock: () => DateTime.now().add(const Duration(days: 1)),
      );
      await later.save(train(), tripId: id);
      await later.save(hotel(), tripId: id);
      expect((await s.travel.trip(id))!.trip.name, 'Anuppur');
    },
  );

  test('Calangute, Goa is still Goa', () async {
    final t = await s.save(
      read('IndiGo 6E 2134 DEL-GOI 25 Dec 2026 10:40 PNR QX7K2P'),
    );
    expect((await s.travel.trip(t.tripId))!.trip.name, 'Goa');
    await s.save(
      read(
        'Booking ID NH7712345 confirmed. Hotel Sea Breeze, Calangute, Goa. '
        'Check-in: 25 Dec 2026, Check-out: 28 Dec 2026',
      ),
      tripId: t.tripId,
    );
    expect((await s.travel.trip(t.tripId))!.trip.name, 'Goa');
  });

  test('the missing way home comes after a bus already booked', () async {
    final t = await s.save(train());
    final bus = await s.save(
      read('bus amarkantak to jabalpur 22 dec 2:30 pm 1840'),
      tripId: t.tripId,
    );
    final list = await s.bookings(tripId: t.tripId);
    final home = tripGaps(list).singleWhere((g) => g.kind == GapKind.wayHome);
    final last = list.singleWhere((b) => b.id == bus.id);
    expect(home.at.isBefore(last.row.startAt), isFalse);
  });

  test('no reminder is offered for a train about to leave', () {
    final now = DateTime(2026, 12, 16, 18, 43);
    DateTime? at(DateTime start) =>
        BookingService.remindTime(BookingKind.train, start, true, now);
    expect(at(DateTime(2026, 12, 16, 18, 55)), isNull);
    expect(at(DateTime(2026, 12, 16, 22)), DateTime(2026, 12, 16, 20));
  });
}
