import 'dart:math' as math;
import 'dart:ui';

import 'package:ascent/core/travel/ticket_parser.dart';
import 'package:ascent/core/travel/ticket_reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const p = TicketParser();
  final now = DateTime(2026, 12, 16, 10);
  TicketDraft read(String t, {BookingKind? hint, bool typed = false}) =>
      p.parse(t, now: now, hint: hint, typed: typed);

  group('train', () {
    test('an IRCTC ticket with a passenger table', () {
      final d = read('''
Electronic Reservation Slip (ERS)
Booked From Boarding At To
H NIZAMUDDIN (NZM) H NIZAMUDDIN (NZM) PENDRA ROAD (PND)
Start Date* 19-Dec-2026 Departure* 17:25 19-Dec-2026 Arrival* 09:35 20-Dec-2026
PNR Train No./Name Class
2453180967 12824 / CG SMPRK KRNTI SLEEPER CLASS (SL)
Quota Distance Booking Date
GENERAL (GN) 1017 KM 02-Dec-2026 11:20:14 HRS
Passenger Details
# Name Age Gender Booking Status Current Status
1. ARUN SINGH 28 M CNF/S4/33/LOWER CNF/S4/33/LOWER
2. RAVI KUMAR 29 M CNF/S4/34/MIDDLE CNF/S4/34/MIDDLE
3. NEHA SHARMA 27 F WL/12 CNF/S4/35/UPPER
4. KARAN MEHTA 30 M WL/13 RAC/4
Payment Details
Ticket Fare ₹ 2,560.00
IRCTC Convenience Fee (Incl. of GST) ₹ 17.70
Total Fare (all inclusive) ₹ 2,577.70
''');
      expect(d.kind, BookingKind.train);
      expect(d.ref, '2453180967');
      expect(d.number, '12824');
      expect(d.title, startsWith('Cg Smprk Krnti'));
      expect(d.from, 'Hazrat Nizamuddin');
      expect(d.to, 'Pendra Road');
      expect(d.start, DateTime(2026, 12, 19, 17, 25));
      expect(d.end, DateTime(2026, 12, 20, 9, 35));
      expect(d.price, 2577.70);
      expect(d.note, 'Sleeper');
      expect(
        '${d.seats}',
        '[Arun Singh:S4 33, Ravi Kumar:S4 34, Neha Sharma:S4 35, Karan Mehta:RAC 4]',
      );
      expect(d.status, BookingStatus.confirmed);
      expect(d.missing, isEmpty);
    });

    test('the IRCTC message', () {
      final d = read(
        'PNR:2453180967,TRN:12824,DOJ:19-12-26,SL,NZM-PND,DP:17:25,'
        'ARUN SINGH+3,S4 33,S4 34,S4 35,S4 36,Fare:2600.00,SC:17.7+PG CHGS',
      );
      expect(d.kind, BookingKind.train);
      expect(d.start, DateTime(2026, 12, 19, 17, 25));
      expect(d.startTimed, isTrue);
      expect(d.to, 'Pendra Road');
      expect(d.seats.map((s) => s.label), ['S4 33', 'S4 34', 'S4 35', 'S4 36']);
      expect(d.seats.first.name, 'Arun Singh');
      expect(d.price, 2600);
    });

    test('the older message shape with P1, P2', () {
      final d = read(
        'PNR:8524877966,TRAIN:12650,DOJ:22/12/26,TIME:08:40,SL,NZM TO SBC,'
        'P1 S6,33 P2 S6,34 FARE:1810,SC:22.42+PG CHGS',
      );
      expect(d.ref, '8524877966');
      expect(d.number, '12650');
      expect(d.to, 'Bengaluru');
      expect(d.seats.map((s) => s.label), ['S6 33', 'S6 34']);
      expect(d.start, DateTime(2026, 12, 22, 8, 40));
      expect(d.price, 1810);
    });

    test('a waiting list stays waiting, with no made-up seat', () {
      final d = read(
        'PNR:2453180999,TRN:12823,DOJ:22-12-26,3A,PND-NZM,DP:16:24,'
        'ARUN SINGH+1,GNWL 12,GNWL 13,Fare:3200',
      );
      expect(d.status, BookingStatus.waiting);
      expect(d.seats.map((s) => s.label), ['Waiting 12', 'Waiting 13']);
    });

    test('a photo that split the table still matches people to berths', () {
      final d = read('''
Electronic Reservation Slip
PNR
2453180967
Train No./Name
12824/CG SMPRK KRNTI
1 ARUN SINGH 28 M
2 RAVI KUMAR 29 M
CNF/S4/33/LOWER
CNF/S4/34/MIDDLE
Departure 17:25 19-Dec-2O26
''');
      expect('${d.seats}', '[Arun Singh:S4 33, Ravi Kumar:S4 34]');
      expect(d.start, DateTime(2026, 12, 19, 17, 25));
    });

    test('missing pieces are asked for, never invented', () {
      final d = read('IRCTC train ticket PNR 2453180967');
      expect(d.ref, '2453180967');
      expect(d.start, isNull);
      expect(d.missing, ['date', 'where it goes']);
    });
  });

  group('flight', () {
    test('an airline itinerary', () {
      final d = read('''
IndiGo
PNR / Booking Reference: QX7K2P   Status: Confirmed
Flight 6E 2134
Sat, 19 Dec 2026
06:15 DEL Delhi T1  -  08:25 GOI Goa
Passengers
1. Mr Arun Singh Seat 12A
2. Ms Neha Sharma Seat 12B
Total Amount Paid INR 11,480
''');
      expect(d.kind, BookingKind.flight);
      expect(d.title, 'IndiGo');
      expect(d.number, '6E 2134');
      expect(d.ref, 'QX7K2P');
      expect((d.from, d.to), ('Delhi', 'Goa'));
      expect(d.start, DateTime(2026, 12, 19, 6, 15));
      expect(d.end, DateTime(2026, 12, 19, 8, 25));
      expect('${d.seats}', '[Arun Singh:12A, Neha Sharma:12B]');
      expect(d.price, 11480);
    });

    test('landing after midnight is the next day', () {
      final d = read(
        'Air India AI 887 flight 21 Dec 2026 BOM 22:50 - DEL 01:05 PNR: 7HGT4K',
      );
      expect(d.end, DateTime(2026, 12, 22, 1, 5));
    });
  });

  group('hotel', () {
    test('a voucher', () {
      final d = read('''
Booking Confirmation Voucher
Booking ID: NH7301245566
Hotel Shreemata Sadan
Address: Near Narmada Temple, Amarkantak, Madhya Pradesh 484886
Phone: +91 76292 69435
Check-in: Sun, 20 Dec 2026, 12:00 PM
Check-out: Tue, 22 Dec 2026, 11:00 AM
Guest Name: Neha Sharma
2 Rooms, 4 Adults, 2 Nights
Total Amount: ₹ 6,000
''');
      expect(d.kind, BookingKind.stay);
      expect(d.title, 'Hotel Shreemata Sadan');
      expect(d.ref, 'NH7301245566');
      expect(d.start, DateTime(2026, 12, 20, 12));
      expect(d.end, DateTime(2026, 12, 22, 11));
      expect(d.address, contains('Amarkantak'));
      expect(d.phone, contains('76292'));
      expect(d.price, 6000);
      expect(d.note, '2 rooms');
      expect(d.seats.single.name, 'Neha Sharma');
    });

    test('the same voucher as one long message', () {
      for (final say in [
        'Booking confirmed Hotel Shreemata Sadan Booking ID NH7312345 '
            'Near Narmada Temple, Amarkantak, Madhya Pradesh 484886 '
            'Check-in 18 Dec 2026 12:00 PM Check-out 20 Dec 2026 11:00 AM '
            '2 rooms Phone 07629269436 Total Amount 6000',
        'Your stay is confirmed! Hotel Shreemata Sadan, Booking ID: NH7312345, '
            'Address: Near Narmada Temple, Amarkantak, Madhya Pradesh 484886, '
            'Check-in: 18 Dec 2026 12:00 PM, Check-out: 20 Dec 2026 11:00 AM, '
            '2 rooms, Contact: 07629269436, Total: Rs 6000',
      ]) {
        final d = read(say);
        expect(d.title, 'Hotel Shreemata Sadan');
        expect(d.ref, 'NH7312345');
        expect(d.address, startsWith('Near Narmada Temple, Amarkantak'));
        expect(d.start, DateTime(2026, 12, 18, 12));
        expect(d.end, DateTime(2026, 12, 20, 11));
        expect(d.phone, contains('7629269436'));
        expect(d.price, 6000);
        expect(d.note, '2 rooms');
      }
    });

    test('both labels on one line, dates on the next', () {
      final d = read('''
OYO 4455 Sunrise Residency
Booking No: ABCD1234
Check-in   Check-out
24 Dec 2026   27 Dec 2026
12:00 PM  11:00 AM
Amount paid Rs. 4,350
''');
      expect(d.start, DateTime(2026, 12, 24, 12));
      expect(d.end, DateTime(2026, 12, 27, 11));
      expect(d.price, 4350);
    });

    test('a message in a sentence', () {
      final d = read(
        'Your booking at Zostel Manali is confirmed. Check-in 02 Jan 2027, '
        '3 nights. Booking ID: ZO-88121. Paid Rs 3,900.',
      );
      expect(d.title, 'Zostel Manali');
      expect(d.start, DateTime(2027, 1, 2));
      expect(d.startTimed, isFalse);
      expect(d.end, DateTime(2027, 1, 5));
      expect(d.ref, 'ZO-88121');
    });
  });

  test('a bus ticket', () {
    final d = read('''
redBus Ticket
Delhi to Manali
Zingbus Travels
Ticket No: TS9K33441
Date of Journey: 24/12/2026
Boarding Point: Kashmere Gate ISBT
Departure: 9:30 PM
Seats: L5, U6
Total Fare: Rs. 2,398
''');
    expect(d.kind, BookingKind.bus);
    expect((d.from, d.to), ('Delhi', 'Manali'));
    expect(d.start, DateTime(2026, 12, 24, 21, 30));
    expect(d.seats.map((s) => s.seat), ['L5', 'U6']);
    expect(d.ref, 'TS9K33441');
    expect(d.address, 'Kashmere Gate ISBT');
    expect(d.price, 2398);
  });

  group('one typed line', () {
    test('train', () {
      final d = read(
        '12824 on 19 dec 5:25 pm, delhi to pendra road, S4 33 to 36, 2600',
        typed: true,
      );
      expect(d.kind, BookingKind.train);
      expect(d.number, '12824');
      expect(d.start, DateTime(2026, 12, 19, 17, 25));
      expect((d.from, d.to), ('Delhi', 'Pendra Road'));
      expect(d.seats.map((s) => s.label), ['S4 33', 'S4 34', 'S4 35', 'S4 36']);
      expect(d.price, 2600);
    });
    test('train number alone is not a price', () {
      final d = read('12824', typed: true);
      expect(d.number, '12824');
      expect(d.price, isNull);
    });
    test('hotel', () {
      final d = read(
        'shreemata sadan 20 dec to 22 dec 6000',
        typed: true,
        hint: BookingKind.stay,
      );
      expect(d.title, 'Shreemata Sadan');
      expect(d.start, DateTime(2026, 12, 20));
      expect(d.end, DateTime(2026, 12, 22));
      expect(d.price, 6000);
    });
    test('flight', () {
      final d = read('6E 2134 del to bom 19 dec 7:30 am 5400', typed: true);
      expect(d.kind, BookingKind.flight);
      expect((d.from, d.to), ('Delhi', 'Mumbai'));
      expect(d.start, DateTime(2026, 12, 19, 7, 30));
      expect(d.price, 5400);
    });
    test('bus and taxi', () {
      final b = read('bus delhi to manali 24 dec 9:30 pm seat L5', typed: true);
      expect(b.kind, BookingKind.bus);
      expect((b.from, b.to), ('Delhi', 'Manali'));
      expect(b.seats.single.seat, 'L5');
      final c = read(
        'taxi pendra road to amarkantak 20 dec 10 am 2000',
        typed: true,
      );
      expect(c.kind, BookingKind.cab);
      expect(c.to, 'Amarkantak');
      expect(c.start, DateTime(2026, 12, 20, 10));
      expect(c.price, 2000);
    });
    test('a January date in December means next year', () {
      expect(read('12824 on 3 jan', typed: true).start, DateTime(2027, 1, 3));
    });
    test('odd input never throws', () {
      for (final s in [
        '',
        '   ',
        '<b>"x',
        '99999999999999',
        '31 feb',
        '0',
        '₹',
        'to to to',
        '1 ' * 400,
      ]) {
        expect(() => read(s, typed: true), returnsNormally);
        for (final k in BookingKind.values) {
          expect(() => read(s, hint: k), returnsNormally);
        }
      }
    });
  });

  test('a cancelled ticket says so', () {
    expect(
      read(
        'IRCTC: Your ticket has been cancelled. PNR 2453180967 train 12824 19-Dec-2026',
      ).status,
      BookingStatus.cancelled,
    );
  });

  test('only real bookings are taken from shared text', () {
    expect(
      p.looksLikeTicket('PNR:2453180967,TRN:12824,DOJ:19-12-26,Fare:2600'),
      isTrue,
    );
    expect(
      p.looksLikeTicket('Booking ID: X1 Check-in 20 Dec 2026 at Hotel Blue'),
      isTrue,
    );
    expect(p.looksLikeTicket('Dinner with Ravi on 19 Dec at 8 pm'), isFalse);
    expect(p.looksLikeTicket('Check in with mom on 20 December'), isFalse);
    expect(p.looksLikeTicket('https://example.com/article'), isFalse);
  });

  group('one typed line in everyday words', () {
    // A Wednesday.
    final now = DateTime(2026, 12, 16, 10);
    for (final (line, kind, from, to, title, start, price) in [
      (
        'delhi to manali bus 21 dec 9:30 pm 1200',
        BookingKind.bus,
        'Delhi',
        'Manali',
        null,
        DateTime(2026, 12, 21, 21, 30),
        1200.0,
      ),
      (
        'taxi from pendra road to amarkantak tomorrow 11am',
        BookingKind.cab,
        'Pendra Road',
        'Amarkantak',
        null,
        DateTime(2026, 12, 17, 11),
        null,
      ),
      (
        'rajdhani to mumbai on friday 4:30 pm',
        BookingKind.train,
        null,
        'Mumbai',
        null,
        DateTime(2026, 12, 18, 16, 30),
        null,
      ),
      (
        'goa flight 3 jan 6am 5400',
        BookingKind.flight,
        null,
        'Goa',
        null,
        DateTime(2027, 1, 3, 6),
        5400.0,
      ),
      (
        'bhopal to ujjain by bus on 21/12 at 6:15 am rs 350',
        BookingKind.bus,
        'Bhopal',
        'Ujjain',
        null,
        DateTime(2026, 12, 21, 6, 15),
        350.0,
      ),
      (
        'manali to delhi bus sat 26 dec 8pm 1100',
        BookingKind.bus,
        'Manali',
        'Delhi',
        null,
        DateTime(2026, 12, 26, 20),
        1100.0,
      ),
      (
        'Hotel Blue 20 to 22 dec, 6000',
        BookingKind.stay,
        null,
        null,
        'Hotel Blue',
        DateTime(2026, 12, 20),
        6000.0,
      ),
      (
        'sun city resort 2 jan to 4 jan 5000',
        BookingKind.stay,
        null,
        null,
        'Sun City Resort',
        DateTime(2027, 1, 2),
        5000.0,
      ),
      (
        'blue lagoon 2 jan to 4 jan 5000',
        BookingKind.stay,
        null,
        null,
        'Blue Lagoon',
        DateTime(2027, 1, 2),
        5000.0,
      ),
    ]) {
      test(line, () {
        final d = const TicketParser().parse(line, now: now, typed: true);
        expect(
          (d.kind, d.from, d.to, d.title, d.start, d.price),
          (kind, from, to, title, start, price),
        );
      });
    }
  });

  test('a hotel whose name has no telling word is still found', () {
    final d = const TicketParser().parse(
      'Booking Confirmed\nHi Arun\nZinnia Amarkantak\n'
      'Check-in: 20 Dec 2026\nCheck-out: 22 Dec 2026\nTotal paid: 6000',
      now: DateTime(2026, 12, 16),
    );
    expect(d.title, 'Zinnia Amarkantak');
    expect(d.missing, isEmpty);
  });

  // Exactly what the phone's reader returned for real files in QA.
  group('as the phone reads it', () {
    TicketDraft photo(String t) =>
        const TicketParser().parse(t, now: DateTime(2026, 12, 16), photo: true);

    test('a train PDF that lost an F and a slash keeps everyone', () {
      final d = photo('''
Booked From  Boarding At  To
H NIZAMUDDIN (NZM)  H NIZAMUDDIN (NZM)  ANUPPUR JN (APR)
Start Date* 19-Dec-2026  Departure* 17:25 19-Dec-2026  Arrival* 11:20 20-Dec-2026
PNR  Train No./Name  Class
8524163970  12824| CG SMPRK KRNTI  SLEEPER CLASS (SL)
Name  Age  Gender  Booking Status  Current Status
1.  ARUN  28  M  CNF/S4/33/LB  CNF/S4/33/LB
RAVI KUMAR  29  M  CNFIS4/34/MB  CNF/S4/34/MB
3.  NEHA  27  RAC/12  CNF/S4/35/UB
4. KARAN  30  M  WL/8  RACI21
Total Fare (all inclusive)  Rs. 2559.50
Indian Railways helpline 139.''');
      expect((d.from, d.to), ('Hazrat Nizamuddin', 'Anuppur'));
      expect(
        [for (final s in d.seats) '${s.name} ${s.label}'],
        ['Arun S4 33', 'Ravi Kumar S4 34', 'Neha S4 35', 'Karan RAC 21'],
      );
      expect((d.price, d.priceOr), (2559.5, null));
    });

    test('a ₹ read as 7 is asked about, never saved silently', () {
      final d = photo('''
Booking confirmed
Zinnia Amarkantak
Address: Near Kalyan Ashram, Amarkantak, Madhya
Pradesh 484886
Check-in  Check-out
Sun, 20 Dec 2026  Tue, 22 Dec 2026
from 12:00 PM  until 10:00 AM
2 rooms, 2 nights, 4 guests
Booking ID: ZN-448210
Total paid: 76,000''');
      expect(d.title, 'Zinnia Amarkantak');
      expect((d.price, d.priceOr), (6000, 76000));
      expect(d.start, DateTime(2026, 12, 20, 12));
      expect(d.end, DateTime(2026, 12, 22, 10));
      // Marked as rupees, or unable to be a ₹: no question.
      expect(photo('Hotel A\nTotal paid: Rs. 76,000').priceOr, isNull);
      expect(photo('Hotel A\nTotal paid: 7,000').priceOr, isNull);
    });

    test('a terminal is not a seat', () {
      final d = photo('''
PNR: K7X2QL
DEL  GOI
Flight 6E 2134
Date: 02 Jan 2027
Departure 07:30 Arrival 10:05
Terminal 1D Gate 43
Mr Arun Seat 12A
Ms Neha Seat 12B''');
      expect(
        [for (final s in d.seats) '${s.name} ${s.label}'],
        ['Arun 12A', 'Neha 12B'],
      );
    });

    test('two towns with a lost arrow between them', () {
      final d = photo('''
redBus ticket - SAMPLE FOR TESTING
Amarkantak  Jabalpur
Journey date: Tue, 22 Dec 2026
Departure: 2:30 PM
Seat numbers: 7, 8, 9, 10
Total fare: Rs. 1,840''');
      expect((d.from, d.to), ('Amarkantak', 'Jabalpur'));
      expect(d.seats.length, 4);
    });
  });

  test('a tilted photo is straightened before its rows are read', () {
    // Two rows, three columns, leaning 4 degrees.
    const tilt = 4.0;
    const a = tilt * math.pi / 180;
    Rect at(double x, double y) => Rect.fromCenter(
      center: Offset(
        x * math.cos(a) - y * math.sin(a),
        x * math.sin(a) + y * math.cos(a),
      ),
      width: 90,
      height: 22,
    );
    final rows = ticketRows([
      ('S4 34', at(900, 140)),
      ('ARUN', at(60, 100)),
      ('28 M', at(450, 100)),
      ('RAVI', at(60, 140)),
      ('S4 33', at(900, 100)),
      ('29 M', at(450, 140)),
    ], tilt: tilt);
    expect(rows, 'ARUN  28 M  S4 33\nRAVI  29 M  S4 34');
  });

  test('a railway SMS for one person keeps the name', () {
    final d = const TicketParser().parse(
      'PNR:7651239870,TRN:12191,DOJ:16-12-26,SL,JBP-NDLS,DP:15:33,ARUN,B2 14,'
      'FARE:900',
      now: DateTime(2026, 12, 16, 10),
    );
    expect(d.seats.single.name, 'Arun');
    expect(d.seats.single.seat, '14');
  });

  test('messages as companies word them', () {
    TicketDraft read(String m) =>
        const TicketParser().parse(m, now: DateTime(2026, 12, 16));
    final a = read(
      'Your Goibibo Booking Reference GO88123 is confirmed. Hotel Sea Breeze, '
      'Calangute, Goa. Check-in: 25 Dec 2026, Check-out: 28 Dec 2026. '
      'Total paid Rs 5400',
    );
    expect(
      (a.ref, a.title, a.address, a.price),
      ('GO88123', 'Hotel Sea Breeze', 'Calangute, Goa', 5400.0),
    );
    final b = read(
      'Dear Guest, your OYO booking no. CXKS1234 at OYO 4521 Sea View, Baga '
      'is confirmed from 25 Dec to 28 Dec. Pay Rs 3200 at hotel.',
    );
    expect((b.ref, b.title), ('CXKS1234', 'OYO 4521 Sea View'));
    expect(b.end, DateTime(2026, 12, 28));
    final c = read(
      'Your IndiGo PNR is QX7K2P. Flight 6E 2134 DEL-GOI on 25 Dec 2026, '
      'departs 10:40, arrives 13:20.',
    );
    expect((c.ref, c.number, c.to), ('QX7K2P', '6E 2134', 'Goa'));
    final d = read(
      'redBus: Ticket no TS12345678, Pune to Goa, 24 Dec 2026 21:30, seat L4, '
      'Paulo Travels. Fare Rs 1100',
    );
    expect((d.ref, d.from, d.to), ('TS12345678', 'Pune', 'Goa'));
    // A date after the word is not a number.
    expect(read('Bus ticket no 24-12-2026 Pune to Goa 21:30').ref, isNull);
  });
}
