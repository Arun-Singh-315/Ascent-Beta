import 'package:flutter/foundation.dart';

import '../journey/trip_journey.dart';

/// Four human-friendly phases for any trip (replaces the 7-step sprawl).
enum TravelStage {
  basics('Basics'),
  book('Book'),
  days('Days'),
  ready('Ready');

  const TravelStage(this.label);
  final String label;
}

@immutable
class ReadinessItem {
  const ReadinessItem({
    required this.id,
    required this.title,
    required this.detail,
    required this.done,
    this.isWarning = false,
  });

  final String id;
  final String title;
  final String detail;
  final bool done;
  final bool isWarning;
}

/// Transparent readiness summary powering the momentum bar, "X of 4 · Y%
/// complete" stats, proactive missing alerts, and smart checklist.
@immutable
class TripReadiness {
  const TripReadiness({
    required this.stagesDone,
    required this.currentStage,
    required this.percent,
    required this.doneCount,
    required this.totalCount,
    required this.warnings,
    required this.checklist,
  });

  /// Which of the 4 stages are complete.
  final Map<TravelStage, bool> stagesDone;
  final TravelStage currentStage;

  /// 0–100 integer readiness score.
  final int percent;
  final int doneCount;
  final int totalCount;

  /// Auto-detected items that could trip the traveller up (missing return
  /// ticket, missing stay on an overnight trip, etc.).
  final List<ReadinessItem> warnings;

  /// Combined smart prep checklist with live completion state.
  final List<ReadinessItem> checklist;

  int get leftCount => (totalCount - doneCount).clamp(0, totalCount);
  bool get isReady => percent >= 100;
}

/// Computes an honest, transparent 4-stage readiness score from [journey].
/// Never invents fake progress or traps users when a step isn't needed.
TripReadiness computeTripReadiness(
  TripJourney journey, {
  Set<String> checkedIds = const {},
}) {
  final trip = journey.trip.trip;
  final hasDates = trip.startDay != null && trip.endDay != null;
  final nights = hasDates
      ? trip.endDay!.difference(trip.startDay!).inDays.clamp(0, 365)
      : 0;
  final basicsDone = trip.name.trim().isNotEmpty && hasDates;

  final hasOut = journey.there != null;
  final hasBack = journey.back != null;
  final hasStay = nights == 0 || journey.room != null;
  final bookDone = hasOut && (nights == 0 || hasBack) && hasStay;

  final daysStep = journey.step(TripStep.see);
  final daysDone =
      daysStep.state == StepMark.done ||
      journey.plan?.stops.isNotEmpty == true ||
      journey.steps[TripStep.live.index].state == StepMark.done;

  final readyStep = journey.step(TripStep.ready);
  final (rDone, rTotal) = journey.ready;
  final readyDone =
      readyStep.state == StepMark.done || (rTotal > 0 && rDone >= rTotal);

  final stagesDone = <TravelStage, bool>{
    TravelStage.basics: basicsDone,
    TravelStage.book: bookDone,
    TravelStage.days: daysDone,
    TravelStage.ready: readyDone,
  };

  final warnings = <ReadinessItem>[
    if (!hasOut)
      const ReadinessItem(
        id: 'missing_out',
        title: 'Outbound ticket missing',
        detail: 'Add train, flight, bus, or paste SMS/PDF to auto-fill.',
        done: false,
        isWarning: true,
      ),
    if (nights > 0 && !hasBack)
      const ReadinessItem(
        id: 'missing_return',
        title: 'Return ticket missing',
        detail: 'Add your return or set a reminder so you don’t get stranded.',
        done: false,
        isWarning: true,
      ),
    if (nights > 0 && !hasStay)
      const ReadinessItem(
        id: 'missing_stay',
        title: 'Stay not added yet',
        detail: 'Add your hotel or friend’s address for check-in info.',
        done: false,
        isWarning: true,
      ),
  ];

  // Proactive forget-me-not checklist tailored to the trip's actual shape.
  final isWinter =
      trip.startDay != null &&
      const {11, 12, 1, 2}.contains(trip.startDay!.month);
  final checklist = <ReadinessItem>[
    ReadinessItem(
      id: 'id_proof',
      title: 'Photo ID proof (Aadhaar / PAN)',
      detail: 'Needed for train, flight & hotel check-in',
      done: checkedIds.contains('id_proof'),
    ),
    ReadinessItem(
      id: 'tickets_offline',
      title: 'Tickets saved offline',
      detail: hasOut
          ? 'Stored inside Ascent — works without signal'
          : 'Upload PDF or screenshot so it works offline',
      done: hasOut || checkedIds.contains('tickets_offline'),
    ),
    if (isWinter)
      ReadinessItem(
        id: 'warm_layers',
        title: 'Warm layers / light jacket',
        detail: 'Auto-added for winter travel weather',
        done: checkedIds.contains('warm_layers'),
      ),
    ReadinessItem(
      id: 'charger_bank',
      title: 'Charger & power bank',
      detail: 'For maps, tickets & photos on the go',
      done: checkedIds.contains('charger_bank'),
    ),
    if (nights > 0)
      ReadinessItem(
        id: 'meds_toiletries',
        title: 'Medicines & essentials',
        detail: 'Keep daily doses & basics handy',
        done: checkedIds.contains('meds_toiletries'),
      ),
  ];

  final stagesCompleted = stagesDone.values.where((v) => v).length;
  final currentStage = stagesDone.entries
      .firstWhere(
        (e) => !e.value,
        orElse: () => const MapEntry(TravelStage.ready, true),
      )
      .key;

  final doneChecklist = checklist.where((i) => i.done).length;
  final totalUnits = checklist.length + warnings.length;
  final doneUnits = doneChecklist;
  final percent = ((stagesCompleted / 4) * 100).round();

  return TripReadiness(
    stagesDone: stagesDone,
    currentStage: currentStage,
    percent: percent,
    doneCount: doneUnits,
    totalCount: totalUnits,
    warnings: warnings,
    checklist: checklist,
  );
}
