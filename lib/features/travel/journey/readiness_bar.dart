import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/surface_tokens.dart';
import '../../../app/theme/text_styles.dart';
import '../../../app/theme/travel_palette.dart';
import '../../../core/services/haptics.dart';
import '../../../core/travel/booking_apps.dart';
import '../../../core/travel/trip_plan_service.dart';
import '../../../shared/icons/app_icons.dart';
import '../../../shared/widgets/ascent_sheet.dart';
import '../plan/book_box.dart';
import 'trip_journey.dart';
import 'trip_readiness.dart';

/// Single calm, progressive-disclosure vertical step flow for any trip.
///
/// Replaces competing progress bars, warning boxes, and stacked yellow cards
/// with one linear checklist channel:
/// - **Completed steps** collapse to 1 calm line with a ✓ and `Edit`.
/// - **Only the active step** expands to show exact missing items + clear
///   bordered actions (`Book in apps`, `Add ticket`, `Open checklist`, etc.).
/// - **Upcoming steps** stay quiet 1-line rows until previous steps finish
///   (and remain tappable anytime if the user wants to jump ahead).
class TripChannelFlow extends StatelessWidget {
  const TripChannelFlow({
    super.key,
    required this.journey,
    required this.readiness,
    required this.onEditBasics,
    required this.onBookApps,
    required this.onAddTicket,
    required this.onEditDays,
    required this.onOpenChecklist,
  });

  final TripJourney journey;
  final TripReadiness readiness;
  final VoidCallback onEditBasics;
  final VoidCallback onBookApps;
  final VoidCallback onAddTicket;
  final VoidCallback onEditDays;
  final VoidCallback onOpenChecklist;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final trip = journey.trip;
    final start = trip.trip.startDay;
    final end = trip.trip.endDay;
    final nights = start != null && end != null
        ? end.difference(start).inDays.clamp(0, 365)
        : 0;
    final doneStages = readiness.stagesDone.values.where((v) => v).length;
    final active = readiness.currentStage;

    final dateText = start == null
        ? 'Add dates'
        : end == null || start == end
        ? DateFormat('d MMM').format(start)
        : '${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM').format(end)}';
    final partyText = trip.people.length <= 1
        ? 'Just you'
        : '${trip.people.length} people';

    final hasOut = journey.there != null;
    final hasBack = journey.back != null;
    final hasStay = nights == 0 || journey.room != null;
    final placesCount = journey.plan?.stops.length ?? 0;
    final (rDone, rTotal) = journey.ready;

    Widget actionPill({
      required Key key,
      required String label,
      required IconData icon,
      required VoidCallback onTap,
      bool primary = false,
    }) => Expanded(
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: primary ? p.leaf.withValues(alpha: .14) : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: primary ? p.leaf : p.line,
              width: primary ? 1.25 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: primary ? p.leafInk : p.ink),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AscentTextStyles.button.copyWith(
                    color: primary ? p.leafInk : p.ink,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    Widget legChip(String label, bool ok) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: ok ? p.leaf : p.clay.withValues(alpha: .55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ok ? AppIcons.check : AppIcons.schedule,
            size: 12,
            color: ok ? p.leafInk : p.clay,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: AscentTextStyles.meta.copyWith(
              fontSize: 11.5,
              color: ok ? p.leafInk : p.ink,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );

    return Container(
      key: const ValueKey('trip_readiness_bar'),
      padding: const EdgeInsets.all(AppSpace.s16),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  readiness.isReady
                      ? 'All set for ${trip.trip.name}'
                      : 'Next steps',
                  style: AscentTextStyles.label.copyWith(color: p.ink),
                ),
              ),
              Text(
                '$doneStages of 4 done',
                key: const ValueKey('trip_readiness_stat'),
                style: AscentTextStyles.meta.copyWith(
                  color: readiness.isReady ? p.leafInk : p.soft,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              minHeight: 5,
              value: (readiness.percent / 100).clamp(0.0, 1.0),
              backgroundColor: p.line,
              valueColor: AlwaysStoppedAnimation<Color>(p.leaf),
            ),
          ),
          const SizedBox(height: 14),
          _ChannelStep(
            number: 1,
            title: 'Basics',
            summary: '$dateText · $partyText',
            done: readiness.stagesDone[TravelStage.basics] == true,
            active: active == TravelStage.basics && !readiness.isReady,
            onTap: onEditBasics,
            expandedChild: Row(
              children: [
                actionPill(
                  key: const ValueKey('flow_edit_basics'),
                  label: 'Set dates & people',
                  icon: AppIcons.edit,
                  primary: true,
                  onTap: onEditBasics,
                ),
              ],
            ),
          ),
          _ChannelStep(
            number: 2,
            title: 'Book tickets & stay',
            summary: readiness.stagesDone[TravelStage.book] == true
                ? (nights > 0 ? 'Going, return & stay added' : 'Ticket added')
                : '${[if (!hasOut) 'Going', if (nights > 0 && !hasBack) 'Return', if (nights > 0 && !hasStay) 'Stay'].join(' · ')} needed',
            done: readiness.stagesDone[TravelStage.book] == true,
            active: active == TravelStage.book && !readiness.isReady,
            onTap: onAddTicket,
            expandedChild: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    legChip(hasOut ? 'Going booked' : 'Going missing', hasOut),
                    if (nights > 0) ...[
                      legChip(
                        hasBack ? 'Return booked' : 'Return missing',
                        hasBack,
                      ),
                      legChip(hasStay ? 'Stay added' : 'Stay missing', hasStay),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    actionPill(
                      key: const ValueKey('travel_book_apps'),
                      label: 'Book in apps',
                      icon: AppIcons.openInNew,
                      onTap: onBookApps,
                    ),
                    const SizedBox(width: 8),
                    actionPill(
                      key: const ValueKey('travel_add_ticket'),
                      label: 'Add ticket',
                      icon: AppIcons.ticket,
                      primary: true,
                      onTap: onAddTicket,
                    ),
                  ],
                ),
              ],
            ),
          ),
          _ChannelStep(
            number: 3,
            title: 'Days & places',
            summary: placesCount > 0
                ? '$placesCount ${placesCount == 1 ? 'place' : 'places'} planned'
                : 'Choose sights to plan each day',
            done: readiness.stagesDone[TravelStage.days] == true,
            active: active == TravelStage.days && !readiness.isReady,
            onTap: onEditDays,
            expandedChild: Row(
              children: [
                actionPill(
                  key: const ValueKey('flow_plan_days'),
                  label: placesCount > 0 ? 'Review days' : 'Pick places',
                  icon: AppIcons.place,
                  primary: true,
                  onTap: onEditDays,
                ),
              ],
            ),
          ),
          _ChannelStep(
            number: 4,
            title: 'Get ready',
            summary: rTotal > 0
                ? '$rDone of $rTotal checklist items done'
                : 'Packing, docs & push to Things',
            done: readiness.stagesDone[TravelStage.ready] == true,
            active: active == TravelStage.ready && !readiness.isReady,
            isLast: true,
            onTap: onOpenChecklist,
            expandedChild: Row(
              children: [
                actionPill(
                  key: const ValueKey('trip_readiness_checklist_link'),
                  label: 'Open checklist',
                  icon: AppIcons.checklist,
                  primary: true,
                  onTap: onOpenChecklist,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChannelStep extends StatelessWidget {
  const _ChannelStep({
    required this.number,
    required this.title,
    required this.summary,
    required this.done,
    required this.active,
    required this.onTap,
    required this.expandedChild,
    this.isLast = false,
  });

  final int number;
  final String title;
  final String summary;
  final bool done;
  final bool active;
  final VoidCallback onTap;
  final Widget expandedChild;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final p = context.travel;
    final badgeFill = done
        ? p.leaf
        : active
        ? Colors.transparent
        : Colors.transparent;
    final badgeBorder = done
        ? p.leaf
        : active
        ? p.leafInk
        : p.line;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: badgeFill,
                    border: Border.all(
                      color: badgeBorder,
                      width: active ? 1.6 : 1.1,
                    ),
                  ),
                  child: done
                      ? Icon(AppIcons.check, size: 13, color: p.page)
                      : Text(
                          '$number',
                          style: AscentTextStyles.meta.copyWith(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: active ? p.leafInk : p.soft,
                          ),
                        ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: done ? p.leaf.withValues(alpha: .45) : p.line,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : (active ? 16 : 12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: active ? null : onTap,
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: AscentTextStyles.row.copyWith(
                                  fontWeight: active
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: done || active ? p.ink : p.soft,
                                ),
                              ),
                              if (!active)
                                Text(
                                  summary,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AscentTextStyles.meta.copyWith(
                                    color: p.soft,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (!active)
                          Text(
                            done ? 'Edit' : 'Open ›',
                            style: AscentTextStyles.meta.copyWith(
                              color: done ? p.leafInk : p.soft,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (active) ...[const SizedBox(height: 10), expandedChild],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One-tap launcher sheet to jump straight into pre-filled booking apps
/// (ConfirmTkt, IRCTC, ixigo, Google Flights, MakeMyTrip, Booking.com,
/// Airbnb, redBus, Uber, Ola, BookMyShow) without losing your trip context.
Future<void> showTravelAppsSheet(
  BuildContext context, {
  required String place,
  DateTime? start,
  DateTime? end,
  int people = 1,
  TripPlan? plan,
}) {
  final now = DateTime.now();
  final s = start ?? now.add(const Duration(days: 7));
  final e = end ?? s.add(const Duration(days: 2));
  final sections = <(String, IconData, BookFor)>[
    ('Trains', AppIcons.train, BookFor.train),
    ('Flights', AppIcons.flight, BookFor.fly),
    ('Stays & Hotels', AppIcons.hotel, BookFor.stay),
    ('Events & Shows (BookMyShow)', AppIcons.ticket, BookFor.events),
    ('Buses', AppIcons.bus, BookFor.bus),
    ('Local Cabs', AppIcons.taxi, BookFor.cab),
  ];

  return showAscentSheet<void>(
    context: context,
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final p = ctx.travel;
        return Padding(
          key: const ValueKey('travel_apps_sheet'),
          padding: const EdgeInsets.fromLTRB(
            AppSpace.s16,
            AppSpace.s12,
            AppSpace.s16,
            AppSpace.s20,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            place.trim().isEmpty
                                ? 'Book in apps'
                                : 'Book for $place',
                            style: AscentTextStyles.nowTitle.copyWith(
                              color: p.ink,
                            ),
                          ),
                          Text(
                            'Opens directly in the app or pre-filled search',
                            style: AscentTextStyles.meta.copyWith(
                              color: p.soft,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(AppIcons.close, color: p.soft),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.s8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final (title, icon, kind) in sections) ...[
                        Padding(
                          padding: const EdgeInsets.only(top: 10, bottom: 4),
                          child: Row(
                            children: [
                              Icon(icon, size: 15, color: p.soft),
                              const SizedBox(width: 6),
                              Text(
                                title.toUpperCase(),
                                style: AscentTextStyles.eyebrow.copyWith(
                                  color: p.soft,
                                ),
                              ),
                            ],
                          ),
                        ),
                        for (final app
                            in (plan != null
                                ? appsFor(plan, kind)
                                : bookingApps(
                                    kind,
                                    place: place.trim(),
                                    start: s,
                                    end: e,
                                    india: true,
                                    people: people,
                                  )))
                          InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () async {
                              AscentHaptics.selectionClick();
                              Navigator.of(ctx).pop();
                              await openBookingApp(context, ref, app);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 10,
                                horizontal: 4,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          app.name,
                                          style: AscentTextStyles.row.copyWith(
                                            color: p.ink,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        if (app.note != null)
                                          Text(
                                            app.note!,
                                            style: AscentTextStyles.meta
                                                .copyWith(color: p.soft),
                                          ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    AppIcons.openInNew,
                                    size: 16,
                                    color: p.leafInk,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        Divider(height: 1, color: p.line),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
