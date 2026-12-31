import 'package:intl/intl.dart';

import 'booking_service.dart';
import 'ticket_parser.dart';
import 'travel_service.dart';
import 'trip_itinerary.dart';

/// A single actionable pending item surfaced consistently across Home Header,
/// Home Travel Card, Trip Cockpit, Checklist screen, and Notifications.
class TripPendingItem {
  const TripPendingItem({
    required this.key,
    required this.title,
    required this.route,
    this.isBooking = false,
    this.isPrep = false,
    this.isPack = false,
  });

  final String key;
  final String title;
  final String route;
  final bool isBooking;
  final bool isPrep;
  final bool isPack;
}

/// Complete live pending summary for a trip (zero sensitive data / zero PNRs).
class TripPendingSummary {
  const TripPendingSummary({
    required this.items,
    required this.beforeCount,
    required this.packOpenCount,
    required this.packingUnlocked,
    required this.docsReady,
    required this.docsTotal,
    required this.bookingsDone,
    required this.bookingsTotal,
  });

  final List<TripPendingItem> items;
  final int beforeCount;
  final int packOpenCount;
  final bool packingUnlocked;
  final int docsReady;
  final int docsTotal;
  final int bookingsDone;
  final int bookingsTotal;

  int get totalPending => items.length;
  bool get allClear => items.isEmpty;

  String get shortLine {
    if (items.isEmpty) return 'All set for this trip';
    if (items.length == 1) return '1 left: ${items.first.title}';
    return '${items.length} left: ${items[0].title}, ${items[1].title}';
  }
}

/// Returns the true earliest departure calendar date — accounting for
/// overnight legs that leave BEFORE the event start day (e.g. a 17th train
/// reaching Delhi on 18th for an 18–19 wedding returns **17th**).
DateTime? earliestDepartureDate(
  TripView trip,
  List<BookingView> bookings,
) {
  DateTime? best = trip.trip.startDay == null
      ? null
      : DateTime(
          trip.trip.startDay!.year,
          trip.trip.startDay!.month,
          trip.trip.startDay!.day,
        );
  for (final b in bookings) {
    if (b.cancelled || b.kind == BookingKind.stay || isDocBooking(b)) continue;
    final d = DateTime(b.row.startAt.year, b.row.startAt.month, b.row.startAt.day);
    if (best == null || d.isBefore(best)) {
      best = d;
    }
  }
  return best;
}

/// True when the **Pack day before** section should wake up (<= 1 day before
/// the earliest departure leg, or while live).
bool hasPackingOpened({
  required TripView trip,
  required TripItinerary it,
  required List<BookingView> bookings,
  required DateTime now,
}) {
  if (trip.ended) return false;
  if (it.startedAt != null) return true;
  final dep = earliestDepartureDate(trip, bookings);
  if (dep == null) return false;
  final today = DateTime(now.year, now.month, now.day);
  final daysLeft = calendarDays(today, dep);
  return daysLeft <= 1;
}

/// Clean honest date summary keeping event dates intact and adding an optional
/// overnight-transit note (e.g. `18–19 Dec · Departs 17 Dec`).
({String primary, String? transitNote}) tripDisplayDates(
  TripView trip,
  List<BookingView> bookings,
) {
  final fmt = DateFormat('d MMM');
  final s = trip.trip.startDay;
  final e = trip.trip.endDay;
  String primary;
  if (s == null) {
    primary = 'Dates flexible';
  } else if (e == null || (s.year == e.year && s.month == e.month && s.day == e.day)) {
    primary = fmt.format(s);
  } else if (s.year == e.year && s.month == e.month) {
    primary = '${s.day}–${fmt.format(e)}';
  } else {
    primary = '${fmt.format(s)} – ${fmt.format(e)}';
  }

  String? transitNote;
  final dep = earliestDepartureDate(trip, bookings);
  if (s != null && dep != null) {
    final startCal = DateTime(s.year, s.month, s.day);
    if (dep.isBefore(startCal)) {
      transitNote = 'Departs ${fmt.format(dep)}';
    }
  }
  return (primary: primary, transitNote: transitNote);
}

/// True when a [TripPrepItem] belongs in the **Pack day before** tab instead of
/// the active **Before trip** reminder tab.
bool isPackTimingItem(TripPrepItem item) =>
    item.category == TripPrepCategory.carry ||
    item.timing == TripPrepTiming.nightBefore ||
    item.timing == TripPrepTiming.twoDays ||
    item.timing == TripPrepTiming.dayOf;

/// Categorizes bookings into the clean 3-slot mental model (`Arrive`, `Stay`,
/// `Depart`) while supporting multi-city onward legs (e.g. `Delhi → Bangalore`).
({
  BookingView? arrive,
  List<BookingView> stays,
  BookingView? depart,
  List<BookingView> extras,
}) splitTripBookings(List<BookingView> bookings) {
  final active = bookings
      .where((b) => !b.cancelled && !isDocBooking(b))
      .toList()
    ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));

  final stays = <BookingView>[];
  final transit = <BookingView>[];
  final extras = <BookingView>[];
  for (final b in active) {
    if (b.kind == BookingKind.stay) {
      stays.add(b);
    } else if (b.kind == BookingKind.train ||
        b.kind == BookingKind.flight ||
        b.kind == BookingKind.bus) {
      transit.add(b);
    } else {
      extras.add(b);
    }
  }
  final arrive = transit.isNotEmpty ? transit.first : null;
  final depart = transit.length >= 2 ? transit.last : null;
  if (transit.length > 2) {
    extras.addAll(transit.sublist(1, transit.length - 1));
  }
  return (arrive: arrive, stays: stays, depart: depart, extras: extras);
}

/// Computes the exact single-source-of-truth pending checklist summary for a
/// trip (safe to show on Home Header, Home Card, Trip Cockpit & Notifications).
TripPendingSummary computeTripPendingSummary({
  required TripView trip,
  required TripItinerary it,
  required List<BookingView> bookings,
  required DateTime now,
}) {
  final split = splitTripBookings(bookings);
  final slots = structuredDocsForTrip(
    scope: it.scope,
    purpose: it.purpose,
    customDocs: it.customDocs,
  );
  final docsReady = slots.where((slot) {
    final hasFile =
        (matchDocBooking(slot.key, bookings)?.files.isNotEmpty) ?? false;
    return hasFile ||
        it.vaultDocLinks.containsKey(slot.key) ||
        it.checkedDocs.contains(slot.key);
  }).length;

  final packingOpen = hasPackingOpened(
    trip: trip,
    it: it,
    bookings: bookings,
    now: now,
  );

  final items = <TripPendingItem>[];
  final hasArrive = split.arrive != null;
  final hasStay = split.stays.isNotEmpty || it.skippedStays.contains('own');
  final hasDepart = split.depart != null;

  int bookingsDone = 0;
  const bookingsTotal = 3;
  if (hasArrive) bookingsDone++;
  if (hasStay) bookingsDone++;
  if (hasDepart) bookingsDone++;

  if (!trip.ended) {
    if (!hasArrive && it.skippedSteps.contains('arrive')) {
      items.add(
        TripPendingItem(
          key: 'skip:arrive',
          title: 'Arrival ticket',
          route: '/travel/new?id=${trip.id}&step=arrive',
          isBooking: true,
        ),
      );
    }
    if (!hasStay && it.skippedSteps.contains('stay')) {
      items.add(
        TripPendingItem(
          key: 'skip:stay',
          title: 'Stay in ${it.stops.isNotEmpty ? it.stops.first : trip.trip.name}',
          route: '/travel/new?id=${trip.id}&step=stay',
          isBooking: true,
        ),
      );
    }
    if (!hasDepart && it.skippedSteps.contains('depart')) {
      items.add(
        TripPendingItem(
          key: 'skip:depart',
          title: it.onwardCity.trim().isNotEmpty
              ? 'Ticket to ${it.onwardCity.trim()}'
              : 'Departure ticket',
          route: '/travel/new?id=${trip.id}&step=depart',
          isBooking: true,
        ),
      );
    }
    if (it.isInternational &&
        it.skippedSteps.contains('docs') &&
        docsReady < slots.length) {
      items.add(
        TripPendingItem(
          key: 'skip:docs',
          title: 'Passport & Visa',
          route: '/travel/docs?id=${trip.id}',
        ),
      );
    }
    for (final p in it.prepItems) {
      if (p.done) continue;
      if (isPackTimingItem(p)) {
        if (packingOpen) {
          items.add(
            TripPendingItem(
              key: 'pack:${p.id}',
              title: p.title,
              route: '/travel/checklist?id=${trip.id}&tab=pack',
              isPack: true,
            ),
          );
        }
      } else {
        items.add(
          TripPendingItem(
            key: 'prep:${p.id}',
            title: p.title,
            route: '/travel/checklist?id=${trip.id}&tab=before',
            isPrep: true,
          ),
        );
      }
    }
  }

  final beforeCount = items.where((x) => !x.isPack).length;
  final packOpenCount = it.prepItems
      .where((p) => !p.done && isPackTimingItem(p))
      .length;

  return TripPendingSummary(
    items: items,
    beforeCount: beforeCount,
    packOpenCount: packOpenCount,
    packingUnlocked: packingOpen,
    docsReady: docsReady,
    docsTotal: slots.length,
    bookingsDone: bookingsDone,
    bookingsTotal: bookingsTotal,
  );
}

/// Safe public label for a trip's upcoming route (e.g. `Delhi → Bangalore`
/// or `Bhopal → Delhi`).
String tripRouteSummary(TripItinerary it) {
  final firstStop = it.stops.isNotEmpty ? it.stops.first.trim() : '';
  final onward = it.onwardCity.trim();
  if (firstStop.isNotEmpty && onward.isNotEmpty) {
    return '$firstStop → $onward';
  }
  if (it.hasRoute) return it.routeLine;
  return firstStop;
}

/// Trips that are active or upcoming (includes startDay == today even before
/// the user explicitly taps **Start trip**, so planned trips never vanish!).
List<TripView> tripsInPlayCore(List<TripView> trips, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final open = trips.where((t) => !t.ended).toList();
  final current = open.where((t) => t.isLive(now)).toList();
  final currentIds = {for (final t in current) t.id};
  final future = open
      .where(
        (t) =>
            !currentIds.contains(t.id) &&
            t.trip.startDay != null &&
            !DateTime(
              t.trip.startDay!.year,
              t.trip.startDay!.month,
              t.trip.startDay!.day,
            ).isBefore(today),
      )
      .toList()
    ..sort((a, b) => a.trip.startDay!.compareTo(b.trip.startDay!));
  final futureIds = {for (final t in future) t.id};
  final wrapping = open
      .where(
        (t) =>
            !currentIds.contains(t.id) &&
            !futureIds.contains(t.id) &&
            t.trip.endDay != null &&
            t.trip.endDay!.isBefore(today) &&
            today.difference(t.trip.endDay!).inDays <= 14,
      )
      .toList();
  final flexible = open.where((t) => t.trip.startDay == null).toList();
  return [...current, ...future, ...wrapping, ...flexible];
}

/// Helper to tell whether a trip is truly started/live (explicit gate ONLY:
/// never auto-starts just because today >= startDay!).
bool isTripExplicitlyLive(TripView trip, TripItinerary it) =>
    !trip.ended && it.startedAt != null;

/// Helper mirroring `tripWhen` without importing legacy `journey/`.
String? tripWhenShort(TripView trip, DateTime now) {
  final s = trip.trip.startDay;
  if (s == null) return null;
  final today = DateTime(now.year, now.month, now.day);
  final start = DateTime(s.year, s.month, s.day);
  final days = calendarDays(today, start);
  if (days < 0) return null;
  if (days == 0) return 'Today';
  if (days == 1) return 'Tomorrow';
  return 'In $days days';
}
