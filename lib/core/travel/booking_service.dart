import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../utils/uuid.dart';
import 'ticket_parser.dart';
import 'trip_facts.dart';
import 'travel_service.dart';
import 'travel_split.dart';
import 'travel_stations.dart';

/// Prefix stored in `BookingTable.note` to link an offline uploaded PDF/photo
/// directly to a trip document slot (zero Drift migrations required).
const ascentDocNotePrefix = 'ascent_doc:';

/// True when [b] is an offline travel document (Passport, Visa, Aadhaar, etc.)
/// rather than a transport/stay/event booking.
bool isDocBooking(BookingView b) =>
    b.kind == BookingKind.other &&
    (b.row.note ?? '').startsWith(ascentDocNotePrefix);

/// The original ticket: its name and bytes.
class TicketFile {
  const TicketFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
  String get hash => sha256.convert(bytes).toString();
}

/// A booking with the people on it.
class BookingView {
  const BookingView(this.row, this.seats, {this.files = const []});
  final BookingRow row;
  final List<BookingSeatRow> seats;

  /// The originals' ids and names; the bytes load only when opened.
  final List<({String id, String name})> files;

  String get id => row.id;
  BookingKind get kind => BookingKind.from(row.kind);
  BookingStatus get status => BookingStatus.from(row.status);
  bool get cancelled => status == BookingStatus.cancelled;

  /// "12824, Delhi to Pendra Road", "Hotel Shreemata Sadan".
  String get headline {
    final route = this.route;
    if (kind.moves && route != null) {
      return row.number == null ? route : '${row.number}, $route';
    }
    return row.title;
  }

  String? get route => row.fromPlace != null && row.toPlace != null
      ? '${row.fromPlace} to ${row.toPlace}'
      : row.toPlace == null
      ? null
      : 'To ${row.toPlace}';

  /// When it is over: arrival, check-out, or the end of its day.
  DateTime get until =>
      row.endAt ??
      (row.startTimed
          ? row.startAt.add(const Duration(hours: 3))
          : DateTime(row.startAt.year, row.startAt.month, row.startAt.day + 1));

  /// "S4, 33 to 36", "Seats 12A, 12B", "2 rooms", "Waiting 12".
  String? get seatLine {
    final s = seats.where((x) => x.status != 'cancelled').toList();
    if (s.every((x) => x.seat == null)) {
      if (s.any((x) => x.status == 'waiting')) return 'Waiting list';
      final n = row.note;
      return (n != null && n.startsWith(ascentDocNotePrefix)) ? null : n;
    }
    if (s.any((x) => x.status != 'confirmed')) {
      return [
        for (final x in s) seatOf(x).label,
      ].whereType<String>().toSet().join(', ');
    }
    final byCoach = <String, List<String>>{};
    for (final x in s) {
      if (x.seat != null) (byCoach[x.coach ?? ''] ??= []).add(x.seat!);
    }
    return byCoach.entries
        .map((e) {
          final n = e.value.map(int.tryParse).toList();
          final run =
              n.length > 2 &&
              !n.contains(null) &&
              [
                for (var i = 1; i < n.length; i++) n[i]! - n[i - 1]! == 1,
              ].every((x) => x);
          final seats = run ? '${n.first} to ${n.last}' : e.value.join(', ');
          return e.key.isEmpty
              ? '${s.length == 1 ? 'Seat' : 'Seats'} $seats'
              : '${e.key}, $seats';
        })
        .join(' · ');
  }

  static TicketSeat seatOf(BookingSeatRow r) => TicketSeat(
    name: r.name,
    coach: r.coach,
    seat: r.seat,
    status: r.status,
    personId: r.personId,
  );

  /// Back into a draft, to edit it.
  TicketDraft toDraft() => TicketDraft(
    kind: kind,
    title: row.title,
    number: row.number,
    ref: row.ref,
    status: status,
    start: row.startAt,
    end: row.endAt,
    startTimed: row.startTimed,
    endTimed: row.endAt != null && row.endTimed,
    from: row.fromPlace,
    to: row.toPlace,
    address: row.address,
    phone: row.phone,
    price: row.price,
    note: row.note,
    seats: [for (final s in seats) seatOf(s)],
  );
}

enum GapKind { ride, room, wayHome }

/// Something the bookings leave open: no way from the station, a night with
/// no room, or no ticket home.
class TripGap {
  const TripGap(
    this.kind,
    this.at,
    this.title,
    this.detail, {
    this.from,
    this.to,
  });
  final GapKind kind;
  final DateTime at;
  final String title, detail;
  final String? from, to;
}

DateTime _d(DateTime t) => DateTime(t.year, t.month, t.day);
int _days(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
bool _samePlace(String? a, String? b) {
  if (a == null || b == null) return false;
  final x = cityOf(a).toLowerCase(), y = cityOf(b).toLowerCase();
  return x.contains(y) || y.contains(x);
}

/// What is still missing between [bookings]. Only real holes: nothing is
/// reported when there aren't two ends to compare. [until] is a planned
/// trip's last day, so its nights count before the way back is booked.
List<TripGap> tripGaps(List<BookingView> bookings, {DateTime? until}) {
  final live = bookings.where((b) => !b.cancelled).toList()
    ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
  final rides = live.where((b) => b.kind.moves).toList();
  final stays = live.where((b) => b.kind == BookingKind.stay).toList();
  final out = <TripGap>[];
  if (rides.isEmpty) return out;
  final first = rides.first;
  final arrive = first.row.endAt ?? first.row.startAt;

  // From where you arrive to the first room.
  final stay = stays
      .where((s) => _days(arrive, s.row.startAt).abs() <= 1)
      .firstOrNull;
  if (stay != null && first.kind != BookingKind.cab) {
    final next = rides
        .where((r) => r != first && r.row.startAt.isAfter(first.row.startAt))
        .firstOrNull;
    final covered =
        next != null &&
        !next.row.startAt.isAfter(
          _d(stay.row.startAt).add(const Duration(days: 1)),
        );
    if (!covered) {
      out.add(
        TripGap(
          GapKind.ride,
          arrive,
          '${first.row.toPlace ?? 'Arrival'} to ${stay.row.title}',
          'Not booked yet',
          from: first.row.toPlace,
          to: stay.row.address ?? stay.row.title,
        ),
      );
    }
  }

  // Home again: some ride goes back to where the trip began.
  final home = first.row.fromPlace;
  final back = rides
      .where((r) => r != first && _samePlace(r.row.toPlace, home))
      .firstOrNull;
  final leave =
      back?.row.startAt ??
      until ??
      (stays.isEmpty
          ? null
          : stays.map((s) => s.until).reduce((a, b) => a.isAfter(b) ? a : b));

  // Nights between arriving and leaving with no room and no night journey.
  if (leave != null && (stays.isNotEmpty || back != null || until != null)) {
    final open = <DateTime>[];
    for (
      var n = _d(arrive);
      n.isBefore(_d(leave)) && open.length < 60;
      n = DateTime(n.year, n.month, n.day + 1)
    ) {
      final slept =
          stays.any(
            (s) => !_d(s.row.startAt).isAfter(n) && _d(s.until).isAfter(n),
          ) ||
          rides.any(
            (r) =>
                r.row.endAt != null &&
                !_d(r.row.startAt).isAfter(n) &&
                _d(r.row.endAt!).isAfter(n),
          );
      if (!slept) open.add(n);
    }
    if (open.isNotEmpty) {
      out.add(
        TripGap(
          GapKind.room,
          open.first,
          open.length == 1
              ? 'One night without a room'
              : '${open.length} nights without a room',
          'From ${_dm(open.first)}',
          to: first.row.toPlace,
        ),
      );
    }
  }
  if (home != null && back == null) {
    out.add(
      TripGap(
        GapKind.wayHome,
        // After everything already booked.
        [
          leave ?? arrive,
          for (final r in rides) r.row.endAt ?? r.row.startAt,
        ].reduce((a, b) => a.isAfter(b) ? a : b),
        'The way back to ${cityOf(home)}',
        'I don’t have this ticket',
        from: rides.last.row.toPlace,
        to: home,
      ),
    );
  }
  return out;
}

const _mon = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
String _dm(DateTime d) => '${d.day} ${_mon[d.month - 1]}';

/// "You reach at 10:30, rooms open at 12:00": hours with nowhere to leave
/// the bags. Null when the times fit or aren't known.
({DateTime reach, DateTime open})? earlyArrival(List<BookingView> bookings) {
  final live = bookings.where((b) => !b.cancelled);
  for (final s in live.where((b) => b.kind == BookingKind.stay)) {
    if (!s.row.startTimed) continue;
    for (final r in live.where((b) => b.kind.moves)) {
      final end = r.row.endAt;
      if (end == null || !r.row.endTimed) continue;
      final wait = s.row.startAt.difference(end);
      if (_d(end) == _d(s.row.startAt) && wait >= const Duration(hours: 1)) {
        return (reach: end, open: s.row.startAt);
      }
    }
  }
  return null;
}

/// Bookings: the one write path for tickets and rooms (docs/PRODUCT.md §7).
class BookingService {
  BookingService(this.db, {DateTime Function()? clock, this.myTicketNames})
    : clock = clock ?? DateTime.now;
  final AppDatabase db;
  final DateTime Function() clock;
  late final travel = TravelService(db, clock: clock);

  /// Names on tickets that the person has said are theirs, beside the name
  /// in their profile ("Arun" here, "ARUNSINGH VISEN" on the railway's).
  final List<String> Function()? myTicketNames;

  Stream<void> changes() => db
      .customSelect(
        'SELECT 1 AS booking_changes',
        readsFrom: {
          db.bookingTable,
          db.bookingSeatTable,
          db.bookingFileTable,
          db.tripStopTable,
          db.tripPlanTable,
        },
      )
      .watch()
      .map((_) {});

  Future<List<BookingView>> bookings({String? tripId}) async {
    final rows =
        await (db.select(db.bookingTable)
              ..where(
                (b) =>
                    b.deletedAt.isNull() &
                    (tripId == null
                        ? const Constant(true)
                        : b.tripId.equals(tripId)),
              )
              ..orderBy([(b) => OrderingTerm.asc(b.startAt)]))
            .get();
    return _views(rows);
  }

  Future<BookingView?> booking(String id) async {
    final r = await (db.select(
      db.bookingTable,
    )..where((b) => b.id.equals(id) & b.deletedAt.isNull())).getSingleOrNull();
    return r == null ? null : (await _views([r])).single;
  }

  Future<List<BookingView>> _views(List<BookingRow> rows) async {
    if (rows.isEmpty) return const [];
    final ids = [for (final r in rows) r.id];
    final seats =
        await (db.select(db.bookingSeatTable)
              ..where((s) => s.bookingId.isIn(ids) & s.deletedAt.isNull())
              ..orderBy([(s) => OrderingTerm.asc(s.position)]))
            .get();
    // Names only: a ticket's bytes are never read for a list.
    final f = db.bookingFileTable;
    final files =
        await (db.selectOnly(f)
              ..addColumns([f.id, f.bookingId, f.name])
              ..where(f.bookingId.isIn(ids) & f.deletedAt.isNull()))
            .get();
    return [
      for (final r in rows)
        BookingView(
          r,
          seats.where((s) => s.bookingId == r.id).toList(),
          files: [
            for (final x in files)
              if (x.read(f.bookingId) == r.id)
                (id: x.read(f.id)!, name: x.read(f.name)!),
          ],
        ),
    ];
  }

  /// The next booking to act on: the soonest one not over yet.
  Future<BookingView?> next() async {
    final now = clock();
    for (final b in await bookings()) {
      if (!b.cancelled && !isDocBooking(b) && b.until.isAfter(now)) return b;
    }
    return null;
  }

  Future<TicketFile?> file(String id) async {
    final r = await (db.select(
      db.bookingFileTable,
    )..where((f) => f.id.equals(id) & f.deletedAt.isNull())).getSingleOrNull();
    return r == null ? null : TicketFile(r.name, r.bytes);
  }

  /// The booking this exact file was already read into, if any.
  Future<BookingView?> byFile(String hash) async {
    final r =
        await (db.select(db.bookingFileTable)
              ..where((f) => f.hash.equals(hash) & f.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    return r == null ? null : booking(r.bookingId);
  }

  /// Attaches original PDF/photo files to an existing booking, skipping exact
  /// duplicates by SHA-256 hash. Returns the number of newly attached files.
  Future<int> attachFiles(String bookingId, List<TicketFile> files) async {
    if (files.isEmpty) return 0;
    final now = clock();
    var added = 0;
    await db.transaction(() async {
      final existing =
          await (db.selectOnly(db.bookingFileTable)
                ..addColumns([db.bookingFileTable.hash])
                ..where(
                  db.bookingFileTable.bookingId.equals(bookingId) &
                      db.bookingFileTable.deletedAt.isNull(),
                ))
              .get();
      final seen = {
        for (final r in existing) ?r.read(db.bookingFileTable.hash),
      };
      for (final f in files) {
        if (!seen.add(f.hash)) continue;
        await db
            .into(db.bookingFileTable)
            .insert(
              BookingFileTableCompanion.insert(
                id: newUuid(),
                bookingId: bookingId,
                name: f.name,
                hash: f.hash,
                bytes: f.bytes,
                createdAt: now,
                updatedAt: now,
              ),
            );
        added++;
      }
      await (db.update(db.bookingTable)..where((b) => b.id.equals(bookingId)))
          .write(BookingTableCompanion(updatedAt: Value(now)));
    });
    return added;
  }

  /// Attaches an offline PDF/photo directly to a trip document slot (Passport,
  /// Visa, Aadhaar, Insurance, Permit, etc.) without requiring PNR or dates.
  /// Stored as a soft-tagged `other` booking row so backups carry the bytes.
  Future<String> attachTripDocument({
    required String tripId,
    required String docKey,
    required String title,
    required List<TicketFile> files,
  }) async {
    final tag = 'ascent_doc:$docKey';
    final now = clock();
    return db.transaction(() async {
      final existing =
          await (db.select(db.bookingTable)
                ..where(
                  (b) =>
                      b.tripId.equals(tripId) &
                      b.note.equals(tag) &
                      b.deletedAt.isNull(),
                )
                ..limit(1))
              .getSingleOrNull();
      final bookingId = existing?.id ?? newUuid();
      if (existing == null) {
        await db
            .into(db.bookingTable)
            .insert(
              BookingTableCompanion.insert(
                id: bookingId,
                tripId: tripId,
                kind: BookingKind.other.name,
                title: title,
                startAt: now,
                startTimed: const Value(false),
                endTimed: const Value(false),
                note: Value(tag),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
      final seenRows =
          await (db.selectOnly(db.bookingFileTable)
                ..addColumns([db.bookingFileTable.hash])
                ..where(
                  db.bookingFileTable.bookingId.equals(bookingId) &
                      db.bookingFileTable.deletedAt.isNull(),
                ))
              .get();
      final seen = {
        for (final r in seenRows) ?r.read(db.bookingFileTable.hash),
      };
      for (final f in files) {
        if (!seen.add(f.hash)) continue;
        await db
            .into(db.bookingFileTable)
            .insert(
              BookingFileTableCompanion.insert(
                id: newUuid(),
                bookingId: bookingId,
                name: f.name,
                hash: f.hash,
                bytes: f.bytes,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
      await (db.update(db.bookingTable)..where((b) => b.id.equals(bookingId)))
          .write(BookingTableCompanion(updatedAt: Value(now)));
      return bookingId;
    });
  }

  /// Soft-deletes an attached original ticket file.
  Future<void> removeFile(String fileId) async {
    final now = clock();
    await (db.update(
      db.bookingFileTable,
    )..where((f) => f.id.equals(fileId))).write(
      BookingFileTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
    );
  }

  /// The saved booking [d] is a newer copy of: same kind and number.
  Future<BookingView?> sameAs(TicketDraft d, {String? tripId}) async {
    final ref = d.ref?.trim().toUpperCase();
    if (ref == null || ref.isEmpty) return null;
    String normNum(String? n) =>
        (n ?? '').replaceAll(RegExp(r'\s+'), '').toUpperCase();
    final numD = normNum(d.number);
    for (final b in await bookings(tripId: tripId)) {
      if (b.kind != d.kind || b.row.ref?.toUpperCase() != ref) continue;
      // One flight/bus PNR can cover both the outbound and return legs.
      final numB = normNum(b.row.number);
      if (numD.isNotEmpty && numB.isNotEmpty && numD != numB) {
        continue;
      }
      if (d.kind == BookingKind.stay) {
        final tA = _tidy(b.row.title)?.toLowerCase() ?? '';
        final tB = _tidy(d.title)?.toLowerCase() ?? '';
        final sameDay =
            d.start == null ||
            (b.row.startAt.year == d.start!.year &&
                b.row.startAt.month == d.start!.month &&
                b.row.startAt.day == d.start!.day);
        if (!sameDay || (tA.isNotEmpty && tB.isNotEmpty && tA != tB)) {
          continue;
        }
      }
      if (d.kind.moves) {
        final fromA = _bare(b.row.fromPlace ?? '').trim();
        final toA = _bare(b.row.toPlace ?? '').trim();
        final fromB = _bare(d.from ?? '').trim();
        final toB = _bare(d.to ?? '').trim();
        final hasBothRoutes =
            fromA.isNotEmpty &&
            toA.isNotEmpty &&
            fromB.isNotEmpty &&
            toB.isNotEmpty;
        if (hasBothRoutes && (fromA != fromB || toA != toB)) {
          continue;
        }
        if ((!hasBothRoutes || numD.isEmpty || numB.isEmpty) &&
            d.start != null &&
            b.row.startAt.difference(d.start!).inHours.abs() > 6) {
          continue;
        }
        if (hasBothRoutes &&
            d.start != null &&
            b.row.startAt.difference(d.start!).inHours.abs() > 18) {
          continue;
        }
      }
      return b;
    }
    return null;
  }

  /// The names a trip goes by on a ticket: its own, its place, and the
  /// stations and airports its plan and tickets know ("Hosapete" for Hampi).
  Future<Set<String>> _placesOf(TripView t) async {
    final plan =
        await (db.select(db.tripPlanTable)
              ..where((p) => p.id.equals(t.id) & p.deletedAt.isNull()))
            .getSingleOrNull();
    final facts = plan?.facts == null
        ? const TripFacts()
        : TripFacts.fromJson(jsonDecode(plan!.facts!) as Map<String, dynamic>);
    // Where its tickets arrive ("Madgaon" for Goa), so the way home from
    // there finds it. Where the later ones go is home, not the trip.
    final s = t.trip.startDay, e = t.trip.endDay ?? t.trip.startDay;
    final arrives = [
      if (s != null && e != null)
        for (final b in await bookings(tripId: t.id))
          if (b.kind.moves &&
              _days(s, b.row.startAt) <= _days(b.row.startAt, e))
            b.toDraft().to,
    ];
    return {
      for (final n in [
        ...arrives,
        t.trip.name,
        plan?.place,
        facts.station?.name,
        facts.station?.code,
        facts.airport?.name,
        facts.airport?.code,
      ])
        if (n != null && n.trim().length > 2) _bare(n),
    };
  }

  static String _bare(String s) => ' ${s.toLowerCase()} '
      .replaceAll(RegExp(r'\b(airport|junction|jn|railway|station)\b'), ' ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ');

  /// The trip a ticket belongs to: one whose days touch it, and of those the
  /// one the ticket goes to or leaves; else one whose days hold it, before one
  /// a day away. Null means a new trip.
  Future<TripView?> tripFor(TicketDraft d) async {
    final start = d.start;
    if (start == null) return null;
    final end = d.end ?? start;
    final said = _bare(
      [d.to, d.from, d.address, d.title].whereType<String>().join(' , '),
    );
    TripView? best, there;
    var bestInside = false;
    for (final t in await travel.trips()) {
      if (t.ended) continue;
      final rawS = t.trip.startDay;
      if (rawS == null) continue;
      var s = rawS;
      var e = t.trip.endDay ?? rawS;
      // Match against the union of the trip's explicit dates AND its saved
      // bookings' dates — without ever silently stretching trip.startDay/endDay.
      for (final b in await bookings(tripId: t.id)) {
        if (b.cancelled) continue;
        final bs = _d(b.row.startAt);
        final be = _d(b.row.endAt ?? b.row.startAt);
        if (bs.isBefore(s)) s = bs;
        if (be.isAfter(e)) e = be;
      }
      if (_days(s, end) >= -1 && _days(e, start) <= 1) {
        final inside = _days(s, end) >= 0 && _days(e, start) <= 0;
        if (best == null ||
            (inside && !bestInside) ||
            (inside == bestInside && s.isAfter(best.trip.startDay!))) {
          best = t;
          bestInside = inside;
        }
        if ((there == null || s.isAfter(there.trip.startDay!)) &&
            (await _placesOf(
              t,
            )).any((n) => n.trim().isNotEmpty && said.contains(n))) {
          there = t;
        }
      }
    }
    return there ?? best;
  }

  /// "Amarkantak" from a hotel's address, "Goa" from a ticket.
  static String tripNameFor(TicketDraft d) {
    if (d.kind == BookingKind.stay) {
      final parts = (d.address ?? '')
          .split(',')
          .map((p) => p.replaceAll(RegExp(r'[\d-]+'), '').trim())
          .where(
            (p) =>
                p.length > 2 &&
                !RegExp(
                  r'^(near|opp|road|street|india)\b',
                  caseSensitive: false,
                ).hasMatch(p),
          )
          .toList();
      // "…, Amarkantak, Madhya Pradesh": the town comes before the state.
      if (parts.length >= 2) return parts[parts.length - 2];
      return d.title ?? 'My trip';
    }
    return d.to == null ? d.title ?? 'My trip' : cityOf(d.to!);
  }

  Future<String?> _myName() async => (await (db.select(
    db.userProfileTable,
  )..limit(1)).getSingleOrNull())?.name;

  Future<bool> _isMe(String name, [String? me]) async => [
    ?await _myName(),
    ...?myTicketNames?.call(),
    ?me,
  ].any((m) => _sameName(m, name));

  /// Names on this ticket when none of them is known to be the person, so
  /// the screen can ask "Which one is you?" instead of counting them twice.
  Future<List<String>> whoIsMe(TicketDraft d) async {
    final names = [for (final s in d.seats) ?s.name];
    for (final n in names) {
      if (await _isMe(n)) return const [];
    }
    return names;
  }

  static bool _sameName(String a, String b) {
    String f(String s) => s.trim().toLowerCase().split(RegExp(r'\s+')).first;
    return f(a).length > 1 && f(a) == f(b);
  }

  /// Points each seat at the trip person with that name.
  Future<List<TicketSeat>> match(
    List<TicketSeat> seats,
    List<TripPersonRow> people, {
    String? me,
  }) async {
    final mine = {
      for (final s in seats)
        if (s.name != null && await _isMe(s.name!, me)) s.name!,
    };
    final used = <String>{};
    return [
      for (final s in seats)
        if (s.personId != null)
          s
        else
          () {
            final n = s.name;
            if (n == null) return s;
            final p = people
                .where(
                  (p) =>
                      !used.contains(p.id) &&
                      (p.isMe
                          ? mine.contains(n)
                          : !mine.contains(n) &&
                                (p.name == n || _sameName(p.name, n))),
                )
                .firstOrNull;
            if (p == null) return s;
            used.add(p.id);
            return s.copyWith(personId: () => p.id);
          }(),
    ];
  }

  /// Saves a ticket. The same PNR updates the booking already there. With
  /// no [tripId] it joins the trip on those days, or starts a new one named
  /// after where it goes. [me] is the name on this ticket that is the
  /// person's own. Returns the booking and whether it was an update.
  Future<({String id, String tripId, bool updated, bool newTrip})> save(
    TicketDraft draft, {
    String? tripId,
    bool newTrip = false,
    String? editing,
    List<TicketFile> files = const [],
    bool addBill = false,
    double? myShare,
    String? paidBy,
    bool remind = false,
    String? me,
  }) async {
    final d = draft;
    if (d.missing.isNotEmpty) {
      throw ArgumentError('Add ${d.missing.join(' and ')}.');
    }
    if (d.end != null && d.end!.isBefore(d.start!)) {
      throw ArgumentError('It ends before it starts.');
    }
    return db.transaction(() async {
      final now = clock();
      final old = editing != null
          ? await booking(editing)
          : (newTrip ? null : await sameAs(d, tripId: tripId));
      var trip =
          tripId ??
          (newTrip ? null : old?.row.tripId ?? (await tripFor(d))?.id);
      final made = trip == null;
      if (trip == null) {
        trip = await travel.createTrip(
          name: tripNameFor(d),
          start: d.start,
          end: d.end ?? d.start,
          people: [
            for (final s in d.seats)
              if (s.name != null && !await _isMe(s.name!, me))
                // Two Ravis keep their full names.
                d.seats
                            .where(
                              (x) =>
                                  x.name != null && _sameName(x.name!, s.name!),
                            )
                            .length >
                        1
                    ? s.name!
                    : _first(s.name!),
          ],
        );
      } else {
        await _stretch(trip, d, keepExplicitDates: true);
        if (old == null) await _rename(trip, d);
      }
      final people = (await travel.trip(trip))?.people ?? const [];
      final seats = await match(d.seats, people, me: me);
      final id = old?.id ?? newUuid();
      final row = BookingTableCompanion(
        id: Value(id),
        tripId: Value(trip),
        kind: Value(d.kind.name),
        title: Value(_title(d)),
        number: Value(_tidy(d.number)),
        ref: Value(_tidy(d.ref)),
        status: Value(d.status.name),
        startAt: Value(d.start!),
        startTimed: Value(d.startTimed),
        endAt: Value(d.end),
        endTimed: Value(d.endTimed),
        fromPlace: Value(_tidy(d.from)),
        toPlace: Value(_tidy(d.to)),
        address: Value(_tidy(d.address)),
        phone: Value(_tidy(d.phone)),
        price: Value(d.price),
        note: Value(_tidy(d.note)),
        // A new address needs a new map point and new places.
        lat: old != null && old.row.address != _tidy(d.address)
            ? const Value(null)
            : const Value.absent(),
        lon: old != null && old.row.address != _tidy(d.address)
            ? const Value(null)
            : const Value.absent(),
        nearby: old != null && old.row.address != _tidy(d.address)
            ? const Value(null)
            : const Value.absent(),
        createdAt: Value(old?.row.createdAt ?? now),
        updatedAt: Value(now),
      );
      if (old == null) {
        await db.into(db.bookingTable).insert(row);
      } else {
        await (db.update(
          db.bookingTable,
        )..where((b) => b.id.equals(id))).write(row);
        await (db.update(
          db.bookingSeatTable,
        )..where((s) => s.bookingId.equals(id) & s.deletedAt.isNull())).write(
          BookingSeatTableCompanion(
            updatedAt: Value(now),
            deletedAt: Value(now),
          ),
        );
      }
      for (final (i, s) in seats.indexed) {
        await db
            .into(db.bookingSeatTable)
            .insert(
              BookingSeatTableCompanion.insert(
                id: newUuid(),
                bookingId: id,
                personId: Value(s.personId),
                name: Value(s.name),
                coach: Value(s.coach),
                seat: Value(s.seat),
                status: Value(s.status),
                position: Value(i),
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
      for (final f in files) {
        // Deduplicate per booking (not globally) so a shared round-trip PDF
        // stays attached to both outbound and return legs.
        final already =
            await (db.select(db.bookingFileTable)..where(
                  (x) =>
                      x.bookingId.equals(id) &
                      x.hash.equals(f.hash) &
                      x.deletedAt.isNull(),
                ))
                .getSingleOrNull();
        if (already != null) continue;
        await db
            .into(db.bookingFileTable)
            .insert(
              BookingFileTableCompanion.insert(
                id: newUuid(),
                bookingId: id,
                name: f.name,
                hash: f.hash,
                bytes: f.bytes,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
      // Keep the linked bill in sync on create, update, cancel, or trip move.
      final existingBillId = old?.row.expenseId;
      if (existingBillId != null) {
        if (d.status == BookingStatus.cancelled) {
          await travel.deleteBill(existingBillId);
          await (db.update(db.bookingTable)..where((b) => b.id.equals(id)))
              .write(BookingTableCompanion(expenseId: const Value(null)));
        } else {
          final movedTrip = old!.row.tripId != trip;
          final priceChanged = d.price != null && d.price != old.row.price;
          final newTitle = billTitle(d);
          final titleChanged =
              old.row.title != _title(d) || old.row.toPlace != _tidy(d.to);
          if (movedTrip || priceChanged || titleChanged) {
            await (db.update(
              db.tripExpenseTable,
            )..where((e) => e.id.equals(existingBillId))).write(
              TripExpenseTableCompanion(
                tripId: movedTrip ? Value(trip) : const Value.absent(),
                amount: priceChanged ? Value(d.price!) : const Value.absent(),
                title: titleChanged ? Value(newTitle) : const Value.absent(),
                updatedAt: Value(now),
              ),
            );
            if (priceChanged) {
              final shares =
                  await (db.select(db.tripShareTable)..where(
                        (s) =>
                            s.expenseId.equals(existingBillId) &
                            s.deletedAt.isNull(),
                      ))
                      .get();
              if (shares.length == 1) {
                await (db.update(
                  db.tripShareTable,
                )..where((s) => s.id.equals(shares.single.id))).write(
                  TripShareTableCompanion(
                    amount: Value(d.price!),
                    updatedAt: Value(now),
                  ),
                );
              }
            }
            await travel.moneyInStep(trip: trip);
          }
        }
      } else if (addBill && (d.price ?? 0) > 0) {
        final bill = await travel.addBill(
          tripId: trip,
          title: billTitle(d),
          amount: d.price!,
          paidBy: paidBy,
          at: now,
          myMoneyAmount: myShare,
          category: d.kind == BookingKind.stay
              ? BillCategory.stay
              : d.kind.moves
              ? BillCategory.transport
              : BillCategory.tickets,
        );
        await (db.update(db.bookingTable)..where((b) => b.id.equals(id))).write(
          BookingTableCompanion(expenseId: Value(bill)),
        );
      }
      if (d.status == BookingStatus.cancelled) {
        await setReminder(id, on: false);
      } else if (remind || old?.row.reminderId != null) {
        await setReminder(id, on: true);
      }
      return (id: id, tripId: trip, updated: old != null, newTrip: made);
    });
  }

  /// A trip that took its name from a station ("Anuppur") takes the town you
  /// stay in ("Amarkantak") once a room is added. A name you chose is kept, and
  /// so is the state the town is in.
  Future<void> _rename(String tripId, TicketDraft d) async {
    if (d.kind != BookingKind.stay || d.address == null) return;
    final t = await travel.trip(tripId);
    final have = await bookings(tripId: tripId);
    if (t == null || have.any((b) => b.kind == BookingKind.stay)) return;
    // Only a trip its first ticket made: one you planned has your own name.
    if (!have.any(
      (b) =>
          tripNameFor(b.toDraft()) == t.trip.name &&
          b.row.createdAt.difference(t.trip.createdAt).inSeconds.abs() < 5,
    )) {
      return;
    }
    final name = tripNameFor(d);
    if (name == d.title) return;
    // "Calangute, Goa 403516" is still Goa.
    final state = d.address!
        .replaceAll(RegExp(r'[\d.-]+|,?\s*\bindia\b', caseSensitive: false), '')
        .replaceFirst(RegExp(r'[\s,]+$'), '')
        .split(',')
        .last
        .trim();
    if (state.toLowerCase() == t.trip.name.toLowerCase()) return;
    await (db.update(db.tripTable)..where((x) => x.id.equals(tripId))).write(
      TripTableCompanion(name: Value(name), updatedAt: Value(clock())),
    );
  }

  static String _first(String name) => name.trim().split(RegExp(r'\s+')).first;

  static String billTitle(TicketDraft d) => switch (d.kind) {
    BookingKind.stay => d.title ?? 'Hotel',
    BookingKind.other => d.title ?? 'Booking',
    _ => d.to == null ? d.kind.label : '${d.kind.label} to ${d.to}',
  };

  static String _title(TicketDraft d) {
    final t = _tidy(d.title);
    if (t != null) return t;
    return d.number == null ? d.kind.label : '${d.kind.label} ${d.number}';
  }

  static String? _tidy(String? v) {
    final t = v?.trim().replaceAll(RegExp(r'\s+'), ' ');
    return t == null || t.isEmpty ? null : t;
  }

  /// Sets trip dates from a ticket only when the trip has no dates yet.
  /// When the user already picked explicit start & end dates (e.g. 18–19 Jan),
  /// overnight transit tickets (17 Jan train, 19–20 Jan flight) never silently
  /// inflate a 2-day trip into 4 days.
  Future<void> _stretch(
    String tripId,
    TicketDraft d, {
    bool keepExplicitDates = false,
  }) async {
    final t = await travel.trip(tripId);
    if (t == null) throw ArgumentError('This trip no longer exists.');
    final s = t.trip.startDay, e = t.trip.endDay;
    if (keepExplicitDates && s != null && e != null) return;
    final first = _d(d.start!), last = _d(d.end ?? d.start!);
    await travel.editTrip(
      tripId,
      start: s == null || first.isBefore(s)
          ? Value(first)
          : const Value.absent(),
      end: e == null || last.isAfter(e) ? Value(last) : const Value.absent(),
    );
  }

  /// When a booking should remind you: two hours before a train or bus,
  /// three before a flight, the morning of a check-in. Null once passed.
  static DateTime? remindAt(BookingRow b, DateTime now) =>
      remindTime(BookingKind.from(b.kind), b.startAt, b.startTimed, now);

  /// The same, for a ticket not saved yet.
  static DateTime? remindTime(
    BookingKind k,
    DateTime start,
    bool timed,
    DateTime now,
  ) {
    final day = DateTime(start.year, start.month, start.day, 9);
    final at = !k.moves
        ? (timed && start.isBefore(day.add(const Duration(hours: 1)))
              ? start.subtract(const Duration(hours: 1))
              : day)
        : !timed
        ? DateTime(day.year, day.month, day.day - 1, 20)
        : start.subtract(
            Duration(
              hours: k == BookingKind.flight
                  ? 3
                  : k == BookingKind.cab
                  ? 1
                  : 2,
            ),
          );
    return at.isAfter(now) ? at : null;
  }

  static String reminderTitle(BookingView b) {
    final t = b.row.startTimed
        ? ' at ${b.row.startAt.hour.toString().padLeft(2, '0')}:${b.row.startAt.minute.toString().padLeft(2, '0')}'
        : '';
    return switch (b.kind) {
      BookingKind.stay => 'Check in at ${b.row.title}',
      BookingKind.other => '${b.row.title}$t',
      _ =>
        '${b.kind.label} to ${b.row.toPlace ?? 'your stop'}'
            '${b.row.startTimed ? t : ' tomorrow'}',
    };
  }

  /// Sets or removes the booking's one reminder. Saved as pending; the
  /// alert sync puts it on the phone.
  Future<bool> setReminder(String id, {required bool on}) async {
    final b = await booking(id);
    if (b == null) return false;
    final had = b.row.reminderId;
    if (had != null) await db.reminderDao.deleteReminder(had);
    int? made;
    final at = on ? remindAt(b.row, clock()) : null;
    if (at != null) {
      made = await db.reminderDao.insertReminder(
        ReminderTableCompanion.insert(
          title: reminderTitle(b),
          scheduledAt: at,
          alertSyncPending: const Value(true),
        ),
      );
    }
    await (db.update(db.bookingTable)..where((x) => x.id.equals(id))).write(
      BookingTableCompanion(reminderId: Value(made), updatedAt: Value(clock())),
    );
    return made != null;
  }

  /// Takes a booking away with its bill and reminder (Undo: [restore]).
  Future<DateTime> delete(String id) async {
    final now = clock();
    await db.transaction(() async {
      final b = await booking(id);
      if (b == null) return;
      if (b.row.expenseId != null) await travel.deleteBill(b.row.expenseId!);
      if (b.row.reminderId != null) {
        await db.reminderDao.deleteReminder(b.row.reminderId!);
      }
      // Remove any wake-up alarm tied to this booking so it can't fire after delete.
      final wakeKey = 'wake:$id';
      final wakeChecks =
          await (db.select(db.tripCheckTable)..where(
                (c) =>
                    c.tripId.equals(b.row.tripId) &
                    c.key.equals(wakeKey) &
                    c.deletedAt.isNull(),
              ))
              .get();
      for (final c in wakeChecks) {
        if (c.reminderId != null) {
          await db.reminderDao.deleteReminder(c.reminderId!);
        }
      }
      if (wakeChecks.isNotEmpty) {
        await (db.update(db.tripCheckTable)..where(
              (c) =>
                  c.tripId.equals(b.row.tripId) &
                  c.key.equals(wakeKey) &
                  c.deletedAt.isNull(),
            ))
            .write(
              TripCheckTableCompanion(
                updatedAt: Value(now),
                deletedAt: Value(now),
              ),
            );
      }
      await (db.update(
        db.bookingSeatTable,
      )..where((s) => s.bookingId.equals(id) & s.deletedAt.isNull())).write(
        BookingSeatTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      await (db.update(db.bookingTable)..where((x) => x.id.equals(id))).write(
        BookingTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
      // Its file stops counting as "already here".
      await (db.update(
        db.bookingFileTable,
      )..where((f) => f.bookingId.equals(id) & f.deletedAt.isNull())).write(
        BookingFileTableCompanion(updatedAt: Value(now), deletedAt: Value(now)),
      );
    });
    return now;
  }

  Future<void> restore(String id, DateTime deletedAt) =>
      db.transaction(() async {
        final now = clock();
        final r = await (db.select(
          db.bookingTable,
        )..where((b) => b.id.equals(id))).getSingleOrNull();
        if (r == null) return;
        await (db.update(db.bookingTable)..where((b) => b.id.equals(id))).write(
          BookingTableCompanion(
            updatedAt: Value(now),
            deletedAt: const Value(null),
            reminderId: const Value(null),
          ),
        );
        await (db.update(db.bookingFileTable)..where(
              (f) => f.bookingId.equals(id) & f.deletedAt.equals(deletedAt),
            ))
            .write(
              BookingFileTableCompanion(
                updatedAt: Value(now),
                deletedAt: const Value(null),
              ),
            );
        if (r.expenseId != null) {
          await travel.deleteBill(r.expenseId!, undo: true);
        }
        if (r.reminderId != null) await setReminder(id, on: true);
      });

  // ── Nearby ─────────────────────────────────────────────────────────────

  Future<void> saveNearby(
    String id,
    LocationFix at,
    List<NearbyPlace> places,
  ) => (db.update(db.bookingTable)..where((b) => b.id.equals(id))).write(
    BookingTableCompanion(
      lat: Value(at.lat),
      lon: Value(at.lon),
      nearby: Value(jsonEncode([for (final p in places) p.toJson()])),
      updatedAt: Value(clock()),
    ),
  );

  static List<NearbyPlace>? nearbyOf(BookingRow b) {
    if (b.nearby == null) return null;
    try {
      return [
        for (final p in jsonDecode(b.nearby!) as List)
          NearbyPlace.fromJson(p as Map<String, dynamic>),
      ];
    } catch (_) {
      return null;
    }
  }

  Future<List<TripStopRow>> stops(String tripId) =>
      (db.select(db.tripStopTable)
            ..where((s) => s.tripId.equals(tripId) & s.deletedAt.isNull())
            ..orderBy([
              (s) => OrderingTerm.asc(s.day),
              (s) => OrderingTerm.asc(s.position),
            ]))
          .get();

  /// Adds [places] to the trip; one already there is left as it is.
  Future<int> addStops(
    String tripId,
    List<NearbyPlace> places, {
    DateTime? day,
  }) => db.transaction(() async {
    final now = clock();
    final have = await stops(tripId);
    var added = 0;
    for (final p in places) {
      if (have.any((s) => s.name.toLowerCase() == p.name.toLowerCase())) {
        continue;
      }
      // Picked again, so it no longer counts as left out.
      await (db.delete(db.tripStopTable)..where(
            (s) =>
                s.tripId.equals(tripId) &
                s.deletedAt.isNotNull() &
                s.name.lower().equals(p.name.toLowerCase()),
          ))
          .go();
      await db
          .into(db.tripStopTable)
          .insert(
            TripStopTableCompanion.insert(
              id: newUuid(),
              tripId: tripId,
              name: p.name,
              about: Value(p.about),
              photo: Value(p.photo),
              lat: Value(p.lat),
              lon: Value(p.lon),
              day: Value(day == null ? null : _d(day)),
              position: Value(have.length + added),
              createdAt: now,
              updatedAt: now,
            ),
          );
      added++;
    }
    return added;
  });

  Future<void> markStop(String id, {required bool done}) =>
      (db.update(db.tripStopTable)..where((s) => s.id.equals(id))).write(
        TripStopTableCompanion(
          doneAt: Value(done ? clock() : null),
          updatedAt: Value(clock()),
        ),
      );

  /// Names the person left out of a trip. A stop the planner itself dropped is
  /// deleted for good, so every one still kept here was their choice.
  Future<Set<String>> leftOut(String tripId) async => {
    for (final s in await (db.select(
      db.tripStopTable,
    )..where((s) => s.tripId.equals(tripId) & s.deletedAt.isNotNull())).get())
      s.name.toLowerCase(),
  };

  Future<void> removeStop(String id, {bool undo = false}) =>
      (db.update(db.tripStopTable)..where((s) => s.id.equals(id))).write(
        TripStopTableCompanion(
          deletedAt: Value(undo ? null : clock()),
          updatedAt: Value(clock()),
        ),
      );

  /// Quickly shifts a booking's departure/arrival time by [minutes] (e.g.
  /// `+30` for a flight/train delay or `-30` to undo).
  Future<({DateTime startAt, DateTime? endAt})?> shiftBookingTime(
    String id,
    int minutes,
  ) async {
    final row = await (db.select(
      db.bookingTable,
    )..where((b) => b.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final prev = (startAt: row.startAt, endAt: row.endAt);
    final delta = Duration(minutes: minutes);
    await (db.update(db.bookingTable)..where((b) => b.id.equals(id))).write(
      BookingTableCompanion(
        startAt: Value(row.startAt.add(delta)),
        endAt: Value(row.endAt?.add(delta)),
        updatedAt: Value(clock()),
      ),
    );
    return prev;
  }

  /// Restores exact saved departure/arrival timestamps after an Undo tap.
  Future<void> setBookingTimes(
    String id, {
    required DateTime startAt,
    DateTime? endAt,
  }) => (db.update(db.bookingTable)..where((b) => b.id.equals(id))).write(
    BookingTableCompanion(
      startAt: Value(startAt),
      endAt: Value(endAt),
      updatedAt: Value(clock()),
    ),
  );

  /// Quickly updates booking status (e.g. cancelled vs confirmed) with Undo.
  Future<String?> setBookingStatus(String id, BookingStatus status) async {
    final row = await (db.select(
      db.bookingTable,
    )..where((b) => b.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    final prev = row.status;
    await (db.update(db.bookingTable)..where((b) => b.id.equals(id))).write(
      BookingTableCompanion(
        status: Value(status.name),
        updatedAt: Value(clock()),
      ),
    );
    return prev;
  }
}

/// A place worth seeing near a booking.
class NearbyPlace {
  const NearbyPlace({
    required this.name,
    required this.lat,
    required this.lon,
    required this.meters,
    this.about,
    this.photo,
  });
  final String name;
  final double lat, lon;
  final int meters;
  final String? about, photo;

  Map<String, dynamic> toJson() => {
    'n': name,
    'la': lat,
    'lo': lon,
    'm': meters,
    if (about != null) 'a': about,
    if (photo != null) 'p': photo,
  };
  factory NearbyPlace.fromJson(Map<String, dynamic> j) => NearbyPlace(
    name: j['n'] as String,
    lat: (j['la'] as num).toDouble(),
    lon: (j['lo'] as num).toDouble(),
    meters: (j['m'] as num).toInt(),
    about: j['a'] as String?,
    photo: j['p'] as String?,
  );

  /// "About 300 m", "About 2.4 km": straight-line, so always "about".
  String get away => meters < 950
      ? 'About ${(meters / 50).round().clamp(1, 19) * 50} m'
      : 'About ${(meters / 1000).toStringAsFixed(meters < 9950 ? 1 : 0)} km';
}
