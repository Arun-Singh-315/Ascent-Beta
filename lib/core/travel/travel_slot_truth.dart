import 'booking_service.dart';
import 'ticket_parser.dart';
import 'trip_itinerary.dart';

/// Single source of truth for Travel slot state across Home, Hub, Cockpit,
/// Bookings, BookingScreen, Setup, and Checklists — so no screen ever
/// disagrees about self-host stays, missing PDFs, or the next ticket.

/// True when a trip was launched as a local roaming / quick outing (no
/// arrive, stay, or depart tickets expected).
bool isQuickOutingItinerary(TripItinerary it) =>
    it.skippedSteps.contains('arrive') &&
    it.skippedSteps.contains('stay') &&
    it.skippedSteps.contains('depart');

/// True when two optional dates fall on the same calendar day (a 1-day trip).
bool isSameCalendarDayTrip(DateTime? startDay, DateTime? endDay) {
  if (startDay == null) return false;
  if (endDay == null) return true;
  return startDay.year == endDay.year &&
      startDay.month == endDay.month &&
      startDay.day == endDay.day;
}

/// True when a trip's Stay slot is sorted — either a stay booking exists,
/// the traveller chose self-host / family (`own` or `stay` skipped), the
/// active city chapter doesn't need a stay, or it is a 1-day trip.
bool isStaySorted({
  required TripItinerary it,
  required List<BookingView> stays,
  required bool isOneDay,
}) {
  if (stays.isNotEmpty) return true;
  if (it.skippedStays.contains('own') || it.skippedSteps.contains('stay')) {
    return true;
  }
  final active = it.activeCityChapter;
  if (active != null && !active.needsStay) return true;
  return isOneDay;
}

/// Human-friendly label for why Stay is sorted without a hotel booking.
String stayNotNeededTitle({required TripItinerary it, required bool isOneDay}) {
  if (it.skippedStays.contains('own') || it.skippedSteps.contains('stay')) {
    return 'Staying with family / host';
  }
  if (isOneDay) return 'Day trip · No stay needed';
  final active = it.activeCityChapter;
  if (active != null && !active.needsStay) {
    return 'No stay needed in ${active.city}';
  }
  return 'Stay sorted';
}

/// True only when an active booking genuinely needs an offline PDF/photo:
/// - Transit tickets (`train`, `flight`, `bus`).
/// - Paid stays that have **both** a non-empty booking ref **and** `price > 0`.
/// Never nags for self-host stays, informal hotel names, or address-only notes.
bool bookingNeedsPdf(BookingView b) {
  if (b.cancelled || b.files.isNotEmpty) return false;
  if (b.kind == BookingKind.train ||
      b.kind == BookingKind.flight ||
      b.kind == BookingKind.bus) {
    return true;
  }
  if (b.kind == BookingKind.stay) {
    return (b.row.ref ?? '').trim().isNotEmpty && (b.row.price ?? 0) > 0;
  }
  return false;
}

/// Picks the earliest active moving leg whose arrival/departure hasn't passed
/// yet at [now]. If every leg has already passed, falls back to the most
/// recent active moving leg so history stays reachable in 1 tap.
BookingView? nextUpcomingLeg(List<BookingView> bookings, DateTime now) {
  final moving = bookings.where((b) => !b.cancelled && b.kind.moves).toList()
    ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
  if (moving.isEmpty) return null;
  for (final leg in moving) {
    final cutoff = leg.row.endAt ?? leg.row.startAt;
    if (!cutoff.isBefore(now)) return leg;
  }
  return moving.last;
}
