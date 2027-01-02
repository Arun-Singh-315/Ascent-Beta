import 'package:flutter/foundation.dart';

import 'booking_service.dart';
import 'ticket_parser.dart';
import 'travel_service.dart';
import 'trip_itinerary.dart';

/// Ordered step in planning a trip before it becomes ready / live.
enum TripResumeStep {
  basics,
  intlPrep,
  outbound,
  returnLeg,
  hotels,
  docs,
  missingPdf,
  ready,
}

/// Unified progress snapshot for ANY trip (simple round-trip, multi-city, or
/// international). Used by Home header, Home Travel Card, Travel Hub,
/// `TripBookingsV2Screen`, and post-upload confirmation so every screen reacts
/// immediately when a ticket, hotel, doc, or PDF is added or removed.
@immutable
class TripResumeState {
  const TripResumeState({
    required this.tripId,
    required this.step,
    required this.isInternational,
    required this.routeDone,
    required this.intlDone,
    required this.outboundDone,
    required this.returnDone,
    required this.needsReturn,
    required this.staysDone,
    required this.needsStay,
    required this.docsDone,
    required this.missingPdfCount,
    this.firstMissingPdfId,
    this.firstMissingPdfLabel,
    required this.nextTitle,
    required this.nextActionLabel,
    required this.route,
    required this.doneCount,
    required this.totalCount,
    required this.badges,
  });

  final String tripId;
  final TripResumeStep step;
  final bool isInternational;
  final bool routeDone;
  final bool intlDone;
  final bool outboundDone;
  final bool returnDone;
  final bool needsReturn;
  final bool staysDone;
  final bool needsStay;
  final bool docsDone;

  /// Number of booked tickets / paid stays currently missing an offline PDF.
  final int missingPdfCount;

  /// Booking ID and short label of the first booking missing its PDF so one
  /// tap takes the user straight there to re-attach it.
  final String? firstMissingPdfId;
  final String? firstMissingPdfLabel;

  /// Short human label for the current pending item (e.g. `"Return ticket"`).
  final String nextTitle;

  /// Action button label (e.g. `"Continue: Return ticket"`).
  final String nextActionLabel;

  /// Exact route to open so the user ALWAYS lands where they left off.
  final String route;

  final int doneCount;
  final int totalCount;

  /// Compact ordered status badges for Home & Travel Hub cards.
  /// [skipped] is true when the user explicitly marked the slot "Own stay / skip"
  /// so UI never falsely claims "Hotel ✓" (booked).
  final List<({String label, bool done, bool skipped})> badges;

  bool get isComplete => step == TripResumeStep.ready && missingPdfCount == 0;
}

/// Computes exact step status & resume route for [trip].
/// When [isLive] is true (trip already started), tapping opens Trip Overview.
TripResumeState resolveTripResume({
  required TripView trip,
  required List<BookingView> bookings,
  TripItinerary? itinerary,
  bool isLive = false,
}) {
  final id = trip.id;
  final isIntl = itinerary?.isInternational ?? false;
  final active = bookings.where((b) => !b.cancelled).toList()
    ..sort((a, b) => a.row.startAt.compareTo(b.row.startAt));
  final journeys = active
      .where(
        (b) =>
            b.kind == BookingKind.train ||
            b.kind == BookingKind.flight ||
            b.kind == BookingKind.bus,
      )
      .toList();
  final stays = active.where((b) => b.kind == BookingKind.stay).toList();

  final start = trip.trip.startDay;
  final end = trip.trip.endDay;
  final nights = start != null && end != null
      ? calendarDays(start, end).clamp(0, 365)
      : 0;
  final needsStay = start == null || end == null || nights > 0;
  final needsReturn = itinerary != null
      ? (itinerary.expectedLegs.isNotEmpty
            ? itinerary.expectedLegs.length >= 2
            : itinerary.roundTrip)
      : true;

  bool outboundDone;
  bool outboundSkipped = false;
  bool returnDone;
  bool returnSkipped = false;
  bool staysDone;
  bool staysSkipped = false;
  bool docsDone;
  bool docsSkipped = false;
  bool intlDone = true;

  if (itinerary != null &&
      (itinerary.expectedLegs.isNotEmpty ||
          itinerary.staySlots.isNotEmpty ||
          itinerary.isMultiCity ||
          isIntl)) {
    final r = itinerary.readiness(bookings, needsStay: needsStay);
    final legs = itinerary.expectedLegs;
    final matchedLegs = matchLegs(
      legs,
      bookings,
      links: itinerary.legLinks,
      unlinked: itinerary.unlinkedLegs,
    );
    if (legs.isEmpty) {
      outboundDone = journeys.isNotEmpty;
    } else {
      final firstMatched = matchedLegs.containsKey(legs.first.key);
      final firstSkipped = itinerary.skippedLegs.contains(legs.first.key);
      outboundDone = firstMatched || firstSkipped;
      outboundSkipped = !firstMatched && firstSkipped;
    }
    if (!needsReturn) {
      returnDone = true;
    } else if (r.legsTotal > 0) {
      final remainingLegs = legs.skip(1).toList();
      final anyRemainingBooked = remainingLegs.any(
        (l) => matchedLegs.containsKey(l.key),
      );
      final allRemainingSkipped =
          remainingLegs.isNotEmpty &&
          remainingLegs.every((l) => itinerary.skippedLegs.contains(l.key));
      returnDone = r.legsDone >= r.legsTotal;
      returnSkipped = returnDone && !anyRemainingBooked && allRemainingSkipped;
    } else {
      returnDone = journeys.length >= 2;
    }
    final staySlots = itinerary.staySlots;
    final matchedStays = matchStays(
      staySlots,
      bookings,
      links: itinerary.stayLinks,
      unlinked: itinerary.unlinkedStays,
    );
    if (!needsStay) {
      staysDone = true;
    } else if (itinerary.skippedStays.contains('own') ||
        itinerary.skippedSteps.contains('stay')) {
      // Self-host / staying with family or friends counts as SORTED across
      // every leg — never re-prompt for a hotel after subsequent bookings!
      staysDone = true;
      staysSkipped = stays.isEmpty;
    } else if (r.staysTotal == 0) {
      staysDone = stays.isNotEmpty;
    } else {
      final anyStayBooked = staySlots.any(
        (s) => matchedStays.containsKey(s.key),
      );
      final allStaysSkipped = staySlots.every(
        (s) =>
            !matchedStays.containsKey(s.key) &&
            (itinerary.skippedStays.contains(s.key) ||
                itinerary.skippedStays.contains('own')),
      );
      staysDone = r.staysDone >= r.staysTotal || allStaysSkipped;
      staysSkipped = staysDone && !anyStayBooked && allStaysSkipped;
    }
    final activeDocs = itinerary.docs;
    if (r.docsTotal == 0) {
      docsDone = true;
    } else {
      final anyDocReady = activeDocs.any((d) {
        final hasFile =
            (matchDocBooking(d.key, bookings)?.files.isNotEmpty) ?? false;
        final inVault = itinerary.vaultDocLinks.containsKey(d.key);
        final visaReady = d.key == 'visa' && itinerary.visaState.isReady;
        return hasFile ||
            inVault ||
            visaReady ||
            itinerary.checkedDocs.contains(d.key);
      });
      final allDocsSkipped = activeDocs.every(
        (d) => itinerary.skippedDocs.contains(d.key),
      );
      docsDone = r.docsDone >= r.docsTotal;
      docsSkipped = docsDone && !anyDocReady && allDocsSkipped;
    }
    if (isIntl) {
      final passportRef = end ?? start ?? DateTime.now();
      final passportNotExpired =
          itinerary.passportValidity(passportRef) != PassportValidity.expired;
      final hasPassportFile =
          (matchDocBooking('passport', bookings)?.files.isNotEmpty) ?? false;
      final hasPassport =
          itinerary.vaultDocLinks.containsKey('passport') || hasPassportFile;
      final visaReady = itinerary.visaState.isReady;
      intlDone = passportNotExpired && (visaReady || hasPassport);
    }
  } else {
    outboundDone = journeys.isNotEmpty;
    returnDone = !needsReturn || journeys.length >= 2;
    staysDone = !needsStay || stays.isNotEmpty;
    docsDone = true;
  }

  // Track booked transit tickets (and paid stays with a booking ref) missing
  // an offline PDF. Self-host stays / simple names never nag for a PDF.
  final missingPdf = [
    for (final b in active)
      if (b.files.isEmpty &&
          (b.kind == BookingKind.train ||
              b.kind == BookingKind.flight ||
              b.kind == BookingKind.bus ||
              (b.kind == BookingKind.stay &&
                  (b.row.ref ?? '').trim().isNotEmpty &&
                  (b.row.price ?? 0) > 0)))
        b,
  ];
  final firstMissing = missingPdf.firstOrNull;
  final firstMissingLabel = firstMissing == null
      ? null
      : (firstMissing.row.toPlace?.trim().isNotEmpty ?? false)
      ? '${firstMissing.kind.label} to ${firstMissing.row.toPlace!.trim()}'
      : firstMissing.row.title;

  final badges = <({String label, bool done, bool skipped})>[
    if (isIntl) (label: 'Intl prep', done: intlDone, skipped: false),
    (
      label: 'Outbound',
      done: outboundDone && !outboundSkipped,
      skipped: outboundSkipped,
    ),
    if (needsReturn)
      (
        label: 'Return',
        done: returnDone && !returnSkipped,
        skipped: returnSkipped,
      ),
    if (needsStay) (label: 'Hotel', done: staysDone, skipped: staysSkipped),
    if (itinerary != null && (isIntl || itinerary.isMultiCity))
      (label: 'Docs', done: docsDone && !docsSkipped, skipped: docsSkipped),
    if (missingPdf.isNotEmpty)
      (
        label: missingPdf.length == 1
            ? '1 PDF missing'
            : '${missingPdf.length} PDFs missing',
        done: false,
        skipped: false,
      ),
  ];

  final doneCount = badges.where((b) => b.done || b.skipped).length;
  final totalCount = badges.length;

  TripResumeStep step;
  String nextTitle;
  String nextAction;
  String route;

  if (isLive && missingPdf.isEmpty) {
    step = TripResumeStep.ready;
    nextTitle = 'Trip is live';
    nextAction = 'Open trip';
    route = '/travel/trip?id=$id';
  } else if (isIntl && !intlDone) {
    step = TripResumeStep.intlPrep;
    nextTitle = 'Passport & visa';
    nextAction = 'Continue: Passport & visa';
    route = '/travel/docs?id=$id';
  } else if (!outboundDone) {
    step = TripResumeStep.outbound;
    nextTitle = 'Outbound ticket';
    nextAction = 'Add outbound ticket';
    route = '/travel/new?id=$id&step=arrive';
  } else if (needsReturn && !returnDone) {
    step = TripResumeStep.returnLeg;
    nextTitle = 'Return ticket';
    nextAction = 'Add return ticket';
    route = '/travel/new?id=$id&step=depart';
  } else if (needsStay && !staysDone) {
    step = TripResumeStep.hotels;
    nextTitle = 'Hotel stay';
    nextAction = 'Add hotel stay';
    route = '/travel/new?id=$id&step=stay';
  } else if (itinerary != null &&
      (isIntl || itinerary.isMultiCity) &&
      !docsDone) {
    step = TripResumeStep.docs;
    nextTitle = 'Documents';
    nextAction = 'Check documents';
    route = '/travel/docs?id=$id';
  } else if (missingPdf.isNotEmpty) {
    step = TripResumeStep.missingPdf;
    nextTitle = missingPdf.length == 1
        ? 'PDF missing · $firstMissingLabel'
        : '${missingPdf.length} ticket PDFs missing';
    nextAction = missingPdf.length == 1 ? 'Attach PDF' : 'Attach PDFs';
    route = '/travel/booking?id=${firstMissing!.id}';
  } else {
    step = TripResumeStep.ready;
    nextTitle = 'All set';
    nextAction = 'Open trip';
    route = '/travel/trip?id=$id';
  }

  return TripResumeState(
    tripId: id,
    step: step,
    isInternational: isIntl,
    routeDone: true,
    intlDone: intlDone,
    outboundDone: outboundDone,
    returnDone: returnDone,
    needsReturn: needsReturn,
    staysDone: staysDone,
    needsStay: needsStay,
    docsDone: docsDone,
    missingPdfCount: missingPdf.length,
    firstMissingPdfId: firstMissing?.id,
    firstMissingPdfLabel: firstMissingLabel,
    nextTitle: nextTitle,
    nextActionLabel: nextAction,
    route: route,
    doneCount: doneCount,
    totalCount: totalCount,
    badges: badges,
  );
}
