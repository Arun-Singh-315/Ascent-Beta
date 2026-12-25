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
  ready,
}

/// Unified progress snapshot for ANY trip (simple round-trip, multi-city, or
/// international). Used by Home header, Travel Hub, Home Travel Card,
/// `TripBookingsV2Screen`, and post-upload confirmation so every screen agrees
/// on what is done, what is pending, and where tapping resumes.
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

  /// Short human label for the current pending item (e.g. `"Return ticket"`).
  final String nextTitle;

  /// Action button label (e.g. `"Continue: Return ticket"`).
  final String nextActionLabel;

  /// Exact route to open so the user ALWAYS lands where they left off.
  final String route;

  final int doneCount;
  final int totalCount;

  /// Compact ordered status badges for Home & Travel Hub cards.
  final List<({String label, bool done})> badges;

  bool get isComplete => step == TripResumeStep.ready;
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
      ? end.difference(start).inDays.clamp(0, 365)
      : 0;
  final needsStay = start == null || end == null || nights > 0;
  final needsReturn = itinerary != null && itinerary.expectedLegs.isNotEmpty
      ? itinerary.expectedLegs.length >= 2
      : true;

  bool outboundDone;
  bool returnDone;
  bool staysDone;
  bool docsDone;
  bool intlDone = true;

  if (itinerary != null && (itinerary.isMultiCity || isIntl)) {
    final r = itinerary.readiness(bookings);
    final legs = itinerary.expectedLegs;
    final matchedLegs = matchLegs(legs, bookings, links: itinerary.legLinks);
    outboundDone = legs.isEmpty
        ? journeys.isNotEmpty
        : (matchedLegs.containsKey(legs.first.key) ||
              itinerary.skippedLegs.contains(legs.first.key));
    returnDone = !needsReturn
        ? true
        : (r.legsTotal > 0 ? r.legsDone >= r.legsTotal : journeys.length >= 2);
    staysDone = r.staysTotal == 0 ? !needsStay || stays.isNotEmpty : r.staysDone >= r.staysTotal;
    docsDone = r.docsTotal == 0 ? true : r.docsDone >= r.docsTotal;
    if (isIntl) {
      intlDone = itinerary.visaState.isReady ||
          itinerary.passportExpiry != null ||
          itinerary.vaultDocLinks.containsKey('passport') ||
          matchDocBooking('passport', bookings) != null;
    }
  } else {
    outboundDone = journeys.isNotEmpty;
    returnDone = !needsReturn || journeys.length >= 2;
    staysDone = !needsStay || stays.isNotEmpty;
    docsDone = true;
  }

  final badges = <({String label, bool done})>[
    if (isIntl) (label: 'Intl prep', done: intlDone),
    (label: 'Outbound', done: outboundDone),
    if (needsReturn) (label: 'Return', done: returnDone),
    if (needsStay) (label: 'Hotel', done: staysDone),
    if (itinerary != null && (isIntl || itinerary.isMultiCity))
      (label: 'Docs', done: docsDone),
  ];

  final doneCount = badges.where((b) => b.done).length;
  final totalCount = badges.length;

  TripResumeStep step;
  String nextTitle;
  String nextAction;
  String route;

  if (isLive) {
    step = TripResumeStep.ready;
    nextTitle = 'Trip is live';
    nextAction = 'Open trip';
    route = '/travel/trip?id=$id';
  } else if (isIntl && !intlDone) {
    step = TripResumeStep.intlPrep;
    nextTitle = 'Passport & visa';
    nextAction = 'Continue: Passport & visa';
    route = '/travel/v2/intl-prep?id=$id&from=resume';
  } else if (!outboundDone) {
    step = TripResumeStep.outbound;
    nextTitle = 'Outbound ticket';
    nextAction = 'Add outbound ticket';
    route = '/travel/v2/bookings?id=$id&tab=0&focus=outbound';
  } else if (needsReturn && !returnDone) {
    step = TripResumeStep.returnLeg;
    nextTitle = 'Return ticket';
    nextAction = 'Add return ticket';
    route = '/travel/v2/bookings?id=$id&tab=0&focus=return';
  } else if (needsStay && !staysDone) {
    step = TripResumeStep.hotels;
    nextTitle = 'Hotel stay';
    nextAction = 'Add hotel stay';
    route = '/travel/v2/bookings?id=$id&tab=1';
  } else if (itinerary != null &&
      (isIntl || itinerary.isMultiCity) &&
      !docsDone) {
    step = TripResumeStep.docs;
    nextTitle = 'Documents';
    nextAction = 'Check documents';
    route = '/travel/v2/bookings?id=$id&tab=2';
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
    nextTitle: nextTitle,
    nextActionLabel: nextAction,
    route: route,
    doneCount: doneCount,
    totalCount: totalCount,
    badges: badges,
  );
}
